require "json"
require "open3"
require_relative "human_ruby/extensions"
require_relative "sheet_store"
require_relative "pause_handler"
require_relative "vm_sentinels"

class SpreadsheetWatcher
  include HumanRuby::VmSentinels

  READER_SCRIPT = File.join(File.expand_path("..", __FILE__), "spreadsheet_reader.py")
  POLL_INTERVAL = 0.5

  def initialize(path = nil, store: nil, out: $stdout, err: $stderr, stdin: $stdin,
                 reopen_on_stdin: true, verbose: false, segment_steps: 0,
                 reader: nil, pause: nil, poll_interval: POLL_INTERVAL)
    raise ArgumentError, "SpreadsheetWatcher requires a path or store:" if store.nil? && path.nil?
    @store = store || HumanRuby::LocalStore.new(path)
    @path = @store.path
    @out = out
    @err = err
    @stdin_io = stdin
    @segment_steps = segment_steps.to_i
    @reader = reader
    @poll_interval = poll_interval
    # `reopen_on_stdin` nudges the GUI app (macOS `open`) to refresh the
    # workbook after we write the stdin line. That's only useful when
    # there's an actual TTY/user — under a pipe (tests, scripts), the
    # workbook is being driven headlessly and `open` would launch a
    # real spreadsheet app the test never asked for.
    interactive = @stdin_io.respond_to?(:tty?) && @stdin_io.tty?
    @reopen_on_stdin = reopen_on_stdin && interactive
    @verbose = verbose
    @printed = 0
    @last_mtime = nil
    @pause = pause || HumanRuby::PauseHandler.new
  end

  def watch
    loop do
      sleep @poll_interval
      mtime = safe_mtime
      next unless mtime && mtime != @last_mtime

      result = read_state
      next unless result && result["ok"]

      @last_mtime = mtime
      emit_new_lines(result["stdout"] || [])

      if result["exit_code"].to_s == STDIN_REQUEST
        # Pause-for-stdin: terminal owns input, workbook waits. EOF on
        # our stdin makes `gets` return nil-equivalent — treat as a
        # clean exit so a piped program with too few inputs doesn't
        # hang forever.
        return 0 unless handle_stdin_request
        next
      end

      if result["exit_code"].to_s == EXTENSION_REQUEST
        # Pause-for-extension: dispatch to the registered handler, write
        # the result back. Handler failures aren't fatal to the watcher
        # — the message lands in Extension_error and the workbook's error
        # gate sends the user to the Crash sheet to halt the program.
        return 0 unless handle_extension_request(result["extension"])
        next
      end

      # Fixed-size-segment boundary: the worker reached the fence's Done page
      # (step odometer crossed the budget, program unfinished, no pause). The
      # Done page is a plain dead-end — no extra action — so they just close the
      # workbook. Wait until it's CLOSED (so reopening shows a fresh copy, not a
      # focus of the stale still-open window), then re-base in place and reopen.
      # Silent unless verbose.
      if @segment_steps.positive? && !result["done"] &&
         blank_exit_code?(result["exit_code"]) && fence_reached?(result)
        await_workbook_closed
        handle_segment_boundary(result["step_total"])
        next
      end

      if result["done"] || result["exit_code"]
        return exit_code_for(result["exit_code"])
      end
    end
  end

  private

  # Block until the spreadsheet app has released the workbook (its lock sidecar
  # is gone), so a reopen shows the re-based file instead of focusing the still-
  # open stale window. Only meaningful interactively; if no known lock is present
  # the file is already closed, so this returns at once (never hangs on an app we
  # don't recognize).
  def await_workbook_closed
    return unless @reopen_on_stdin

    @err.puts "human-ruby: close the workbook to load the next part..." if @verbose && workbook_open?
    sleep @poll_interval while workbook_open?
  end

  def workbook_open?
    dir = File.dirname(@path)
    base = File.basename(@path)
    [
      File.join(dir, "~$#{base}"),       # Microsoft Excel owner file
      File.join(dir, ".~lock.#{base}#"), # LibreOffice lock file
    ].any? { |lock| File.exist?(lock) }
  end

  def blank_exit_code?(code)
    code.nil? || code.to_s.strip.empty?
  end

  def fence_reached?(result)
    (result["step_total"].to_i - result["step_base"].to_i) >= @segment_steps
  end

  def handle_segment_boundary(step_total)
    @err.puts "human-ruby: segment complete — continuing the next part" if @verbose
    result = @pause.prepare_segment_seed(@path, step_total.to_i)
    unless result.ok
      @err.puts "human-ruby: segment-seed error: #{result.error}"
      return
    end
    @store.commit
    @last_mtime = nil  # our write changed mtime; force a re-read next tick
    reopen_workbook if @reopen_on_stdin
  end

  def handle_stdin_request
    @err.puts "human-ruby: paused for stdin (close the workbook if it's still open)" if @verbose
    line = @stdin_io.gets
    return false if line.nil?
    result = @pause.write_stdin(@path, line.chomp)
    unless result.ok
      @err.puts "human-ruby: spreadsheet_writer error: #{result.error}"
      return false
    end
    @store.commit
    @last_mtime = nil  # our write changed mtime; force a re-read next tick
    reopen_workbook if @reopen_on_stdin
    true
  end

  def handle_extension_request(request)
    @err.puts "human-ruby: paused for extension (close the workbook if it's still open)" if @verbose
    kind = request && request["kind"]
    args_str = request && request["args"]
    response, error = @pause.dispatch_extension(kind, args_str)
    result = @pause.write_extension(@path, response, error)
    unless result.ok
      @err.puts "human-ruby: extension_response_writer error: #{result.error}"
      return false
    end
    @store.commit
    @last_mtime = nil
    reopen_workbook if @reopen_on_stdin
    true
  end

  def reopen_workbook
    opener = case RUBY_PLATFORM
    when /darwin/ then "open"
    when /mswin|mingw|cygwin/ then "start"
    else "xdg-open"
    end
    system(opener, @path, out: File::NULL, err: File::NULL)
  end

  def safe_mtime
    @store.version
  end

  def read_state
    return @reader.call(@path) if @reader

    @store.refresh
    payload = JSON.generate(path: @path)
    output, status = run_reader(payload)
    return nil unless status.success?
    JSON.parse(output)
  rescue JSON::ParserError
    nil
  end

  def run_reader(payload)
    # Real errors surface via JSON `ok: false`; stderr stays muted so a
    # noisy traceback from a misconfigured shell doesn't leak into the
    # watcher's normal output.
    Open3.capture2(
      "python3", READER_SCRIPT,
      stdin_data: payload, err: File::NULL
    )
  end

  def emit_new_lines(lines)
    return if lines.length <= @printed
    lines[@printed..].each { |line| @out.puts(line) }
    @out.flush
    @printed = lines.length
  end
end
