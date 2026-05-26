require "json"
require "open3"

class SpreadsheetWatcher
  READER_SCRIPT = File.join(File.expand_path("..", __FILE__), "spreadsheet_reader.py")
  WRITER_SCRIPT = File.join(File.expand_path("..", __FILE__), "spreadsheet_writer.py")
  POLL_INTERVAL = 0.5
  # Sentinel the `gets` primitive writes into Exit_code to pause the
  # program for terminal stdin. MRI's `exit "stdin"` raises TypeError
  # (no implicit String→Integer), so a numeric string is the only thing
  # a correct Ruby program can ever land in Exit_code via `exit N` — any
  # non-numeric value is unambiguously a watcher sentinel.
  STDIN_REQUEST = "stdin".freeze

  def initialize(path, out: $stdout, err: $stderr, stdin: $stdin,
                 reopen_on_stdin: true, verbose: false)
    @path = path
    @out = out
    @err = err
    @stdin_io = stdin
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
      sleep POLL_INTERVAL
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

      if result["done"] || result["exit_code"]
        return exit_code_for(result["exit_code"])
      end
    end
  end

  # `human-ruby`'s process exit code mirrors the program's: 0 by default,
  # or whatever the program passed to `exit N`. The STDIN_REQUEST sentinel
  # is a pause signal, not a real exit — treat it as 0 if it ever leaks
  # through (e.g. the writer failed and we're terminating).
  def exit_code_for(value)
    return 0 if value.nil? || value == "" || value.to_s == STDIN_REQUEST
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
    # Suppress stderr on the system-python attempt — when openpyxl isn't
    # installed there it raises a noisy traceback that we silently fall
    # back from. Real errors surface via JSON `ok: false`.
    output, status = Open3.capture2(
      "python3", READER_SCRIPT,
      stdin_data: payload, err: File::NULL
    )
    return [output, status] if status.success?

    Open3.capture2(
      "nix-shell", "-p", "python3Packages.openpyxl",
      "--run", "python3 #{READER_SCRIPT}",
      stdin_data: payload, err: File::NULL
    )
  end

  def run_writer(payload)
    output, status = Open3.capture2(
      "python3", WRITER_SCRIPT,
      stdin_data: payload, err: File::NULL
    )
    return [output, status] if status.success?

    Open3.capture2(
      "nix-shell", "-p", "python3Packages.openpyxl",
      "--run", "python3 #{WRITER_SCRIPT}",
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
