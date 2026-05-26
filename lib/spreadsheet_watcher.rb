require "json"
require "open3"

class SpreadsheetWatcher
  READER_SCRIPT = File.join(File.expand_path("..", __FILE__), "spreadsheet_reader.py")
  POLL_INTERVAL = 0.5

  def initialize(path, out: $stdout, err: $stderr)
    @path = path
    @out = out
    @err = err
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
      if result["done"] || result["exit_code"]
        return exit_code_for(result["exit_code"])
      end
    end
  end

  # Like `ruby`, `human-ruby`'s process exit code mirrors the program's:
  # 0 by default, or whatever the program passed to `exit N`. The
  # `Exit_code` named cell is written by the `exit` primitive's ritual.
  def exit_code_for(value)
    return 0 if value.nil? || value == ""
    int = Integer(value.to_s, exception: false)
    return 0 unless int
    int & 0xff
  end

  private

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

  def emit_new_lines(lines)
    return if lines.length <= @printed
    lines[@printed..].each { |line| @out.puts(line) }
    @out.flush
    @printed = lines.length
  end
end
