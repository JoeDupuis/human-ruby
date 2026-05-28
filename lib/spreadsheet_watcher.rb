require "json"
require "open3"
require_relative "human_ruby/extensions"

class SpreadsheetWatcher
  READER_SCRIPT = File.join(File.expand_path("..", __FILE__), "spreadsheet_reader.py")
  WRITER_SCRIPT = File.join(File.expand_path("..", __FILE__), "spreadsheet_writer.py")
  EXTENSION_WRITER_SCRIPT = File.join(File.expand_path("..", __FILE__), "extension_response_writer.py")
  POLL_INTERVAL = 0.5
  # Sentinel the `gets` primitive writes into Exit_code to pause the
  # program for terminal stdin. MRI's `exit "stdin"` raises TypeError
  # (no implicit String→Integer), so a numeric string is the only thing
  # a correct Ruby program can ever land in Exit_code via `exit N` — any
  # non-numeric value is unambiguously a watcher sentinel.
  STDIN_REQUEST = "stdin".freeze
  # Sibling sentinel for the registered-extension dispatcher. Same safety
  # argument as STDIN_REQUEST — `exit "extension"` raises TypeError in
  # MRI, so the literal can only land in Exit_code via the extension
  # primitive's render path.
  EXTENSION_REQUEST = "extension".freeze

  def initialize(path, out: $stdout, err: $stderr, stdin: $stdin,
                 reopen_on_stdin: true, verbose: false,
                 poll_interval: POLL_INTERVAL)
    @path = path
    @out = out
    @err = err
    @stdin_io = stdin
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

      if result["done"] || result["exit_code"]
        return exit_code_for(result["exit_code"])
      end
    end
  end

  # `human-ruby`'s process exit code mirrors the program's: 0 by default,
  # or whatever the program passed to `exit N`. The pause sentinels
  # (stdin, extension) are signal values, not real exits — treat them as 0
  # if they ever leak through (e.g. the writer failed and we're
  # terminating).
  def exit_code_for(value)
    return 0 if value.nil? || value == ""
    return 0 if [STDIN_REQUEST, EXTENSION_REQUEST].include?(value.to_s)
    int = Integer(value.to_s, exception: false)
    return 0 unless int
    int & 0xff
  end

  private

  def handle_stdin_request
    @err.puts "human-ruby: paused for stdin (close the workbook if it's still open)" if @verbose
    line = @stdin_io.gets
    return false if line.nil?
    line = line.chomp
    payload = JSON.generate(path: @path, line: line)
    output, status = run_writer(payload)
    unless status.success?
      @err.puts "human-ruby: spreadsheet_writer failed: #{output}"
      return false
    end
    result = parse_writer_result(output)
    unless result && result["ok"]
      msg = result && result["error"] ? result["error"] : output
      @err.puts "human-ruby: spreadsheet_writer error: #{msg}"
      return false
    end
    @last_mtime = nil  # our write changed mtime; force a re-read next tick
    reopen_workbook if @reopen_on_stdin
    true
  end

  def handle_extension_request(request)
    @err.puts "human-ruby: paused for extension (close the workbook if it's still open)" if @verbose
    response = ""
    error = ""
    kind = request && request["kind"]
    args_str = request && request["args"]
    if kind.nil? || kind == ""
      error = "watcher: no extension request recorded in the workbook"
    else
      entry = HumanRuby::Extensions.by_kind(kind.to_s)
      if entry.nil?
        error = "no registered extension for kind=#{kind.inspect} (load it with -r)"
      else
        # v1 wire format: args is a pipe-joined string. An empty string
        # means zero args (compiles down to ""), so split("|", -1) would
        # give [""] which the handler would see as one-arg-blank.
        # Normalize to [] for the zero-args case.
        args = args_str.to_s.empty? ? [] : args_str.to_s.split("|", -1)
        begin
          result = entry.handler.call(args)
          response = result.nil? ? "" : result.to_s
        rescue StandardError => e
          error = "#{e.class}: #{e.message}"
        end
      end
    end

    payload = JSON.generate(path: @path, response: response, error: error)
    output, status = run_extension_writer(payload)
    unless status.success?
      @err.puts "human-ruby: extension_response_writer failed: #{output}"
      return false
    end
    parsed = parse_writer_result(output)
    unless parsed && parsed["ok"]
      msg = parsed && parsed["error"] ? parsed["error"] : output
      @err.puts "human-ruby: extension_response_writer error: #{msg}"
      return false
    end
    @last_mtime = nil
    reopen_workbook if @reopen_on_stdin
    true
  end

  def parse_writer_result(output)
    JSON.parse(output)
  rescue JSON::ParserError
    nil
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
    File.mtime(@path)
  rescue Errno::ENOENT
    nil
  end

  def read_state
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

  def run_writer(payload)
    Open3.capture2(
      "python3", WRITER_SCRIPT,
      stdin_data: payload, err: File::NULL
    )
  end

  def run_extension_writer(payload)
    Open3.capture2(
      "python3", EXTENSION_WRITER_SCRIPT,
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
