require "minitest/autorun"
require "fileutils"
require "open3"
require "stringio"
require "json"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "spreadsheet_watcher"

# Tests for the gets-pause path. Two layers, both quick:
#
#   1. spreadsheet_writer.py — verify it writes into the next empty
#      Stdin_data cell and clears Exit_code.
#   2. SpreadsheetWatcher — verify the exit_code = "stdin" branch is
#      detected and that exit_code_for treats the sentinel as non-fatal.
#
# We deliberately don't drive the full polling loop here — that requires
# multiple Python subprocess hops (each costing ~2s via the nix-shell
# fallback on this machine) which makes the suite drag without proving
# anything the e2e tests don't already cover.
class TestSpreadsheetWatcherStdin < Minitest::Test
  BIN = File.expand_path("../bin/human-ruby", __dir__)
  WRITER_SCRIPT = File.expand_path("../lib/spreadsheet_writer.py", __dir__)
  READER_SCRIPT = File.expand_path("../lib/spreadsheet_reader.py", __dir__)

  def setup
    @tmp_dir = File.expand_path("../tmp", __dir__)
    FileUtils.mkdir_p(@tmp_dir)
    @src = File.join(@tmp_dir, "watcher_stdin.rb")
    @xlsx = File.join(@tmp_dir, "watcher_stdin.xlsx")
    File.write(@src, "x = gets\nputs x\n")
    out, status = Open3.capture2e("ruby", BIN, "compile", @src, "-o", @xlsx)
    assert status.success?, "compile failed: #{out}"
  end

  def teardown
    FileUtils.rm_f(@src)
    FileUtils.rm_f(@xlsx)
  end

  # --- writer script -------------------------------------------------------

  def test_writer_fills_first_empty_stdin_row
    set_exit_code("stdin")  # simulate the paused state we're entering from
    result = call_writer(line: "hello world")
    assert result["ok"], "writer returned error: #{result.inspect}"
    assert_kind_of Integer, result["row"]

    state = read_workbook
    assert_equal "hello world", state.fetch("stdin_row1"),
      "writer must write the line into the first empty Stdin_data cell"
    assert_nil state.fetch("exit_code"),
      "writer must clear Exit_code so the watcher exits the pause state"
  end

  def test_writer_appends_on_subsequent_call
    # First gets call: line writes to row 1.
    call_writer(line: "first")
    # Second gets call: writer must skip row 1 (now non-empty) and fill row 2.
    set_exit_code("stdin")
    result = call_writer(line: "second")
    assert result["ok"]

    state = read_workbook
    assert_equal "first", state["stdin_row1"]
    assert_equal "second", state["stdin_row2"]
    assert_nil state["exit_code"]
  end

  def test_writer_strips_trailing_newline
    # The watcher already chomps before sending, but the writer is a
    # belt-and-suspenders guard against a bare "\n" leaking through —
    # our cell-based gets returns the value without a trailing newline.
    result = call_writer(line: "hello\n")
    assert result["ok"]
    state = read_workbook
    assert_equal "hello", state["stdin_row1"]
  end

  # --- watcher branching ---------------------------------------------------

  def test_exit_code_for_treats_stdin_sentinel_as_zero
    # The sentinel must never bubble out as a real process exit code.
    # If it ever does (e.g. the writer failed and we're terminating
    # without consuming it), we treat it as 0 — same as a missing code.
    watcher = SpreadsheetWatcher.new(@xlsx, stdin: StringIO.new)
    assert_equal 0, watcher.exit_code_for("stdin"),
      "exit_code_for(\"stdin\") must return 0 — the sentinel is a pause, not an exit"
    assert_equal 0, watcher.exit_code_for(""),
      "empty exit code stays 0"
    assert_equal 5, watcher.exit_code_for("5"),
      "real numeric exit codes still pass through"
    assert_equal 255, watcher.exit_code_for("511"),
      "exit codes still mod-256 like the original"
  end

  def test_stdin_request_eof_returns_zero
    # EOF on the watcher's stdin (e.g. `echo "" | human-ruby prog.rb`
    # with too few inputs) must terminate cleanly, not hang. We drive
    # this by stubbing read_state to return one stdin-request then a
    # done state, with an EOF'd StringIO as stdin.
    fake_stdin = StringIO.new("")
    out_io = StringIO.new
    err_io = StringIO.new
    watcher = SpreadsheetWatcher.new(
      @xlsx, out: out_io, err: err_io, stdin: fake_stdin,
      reopen_on_stdin: false,
    )

    # Stub mtime + read_state so we don't actually hit Python.
    calls = 0
    watcher.define_singleton_method(:safe_mtime) { calls += 1; Time.at(calls) }
    watcher.define_singleton_method(:read_state) do
      { "ok" => true, "stdout" => [], "done" => false, "exit_code" => "stdin" }
    end
    # Speed up the loop's sleep so we don't wait on the 0.5s poll.
    SpreadsheetWatcher.send(:remove_const, :POLL_INTERVAL)
    SpreadsheetWatcher.const_set(:POLL_INTERVAL, 0.01)

    exit_code = nil
    Timeout.timeout(5) { exit_code = watcher.watch }
    assert_equal 0, exit_code, "EOF stdin must produce exit 0"
  ensure
    SpreadsheetWatcher.send(:remove_const, :POLL_INTERVAL)
    SpreadsheetWatcher.const_set(:POLL_INTERVAL, 0.5)
  end

  private

  def call_writer(line:)
    payload = JSON.generate(path: @xlsx, line: line)
    out, status = run_py(WRITER_SCRIPT, payload)
    raise "writer failed: #{out}" unless status.success?
    JSON.parse(out)
  end

  def set_exit_code(value)
    payload = JSON.generate(path: @xlsx, line: "_seed_")
    # Bypass writer for the setup write — we want to control Exit_code
    # directly without consuming a Stdin row.
    script = <<~PY
      import sys, openpyxl
      wb = openpyxl.load_workbook(sys.argv[1])
      dn = wb.defined_names["Exit_code"]
      sheet, coord = next(iter(dn.destinations))
      wb[sheet][coord.replace("$", "")] = #{value.inspect}
      wb.save(sys.argv[1])
    PY
    out, status = run_py_inline(script, @xlsx)
    raise "set_exit_code failed: #{out}" unless status.success?
  end

  def read_workbook
    script = <<~PY
      import sys, json, openpyxl
      from openpyxl.utils import range_boundaries
      wb = openpyxl.load_workbook(sys.argv[1])
      sd = wb.defined_names["Stdin_data"]
      s, c = next(iter(sd.destinations))
      mc, mr, _, _ = range_boundaries(c.replace("$", ""))
      ws = wb[s]
      ec = wb.defined_names["Exit_code"]
      es, ecoord = next(iter(ec.destinations))
      out = {
        "stdin_row1": ws.cell(row=mr, column=mc).value,
        "stdin_row2": ws.cell(row=mr+1, column=mc).value,
        "exit_code":  wb[es][ecoord.replace("$","")].value,
      }
      print(json.dumps(out))
    PY
    out, status = run_py_inline(script, @xlsx)
    raise "read_workbook failed: #{out}" unless status.success?
    JSON.parse(out)
  end

  def run_py(script_path, stdin_data)
    out, status = Open3.capture2(
      "python3", script_path, stdin_data: stdin_data, err: File::NULL,
    )
    return [out, status] if status.success?
    Open3.capture2(
      "nix-shell", "-p", "python3Packages.openpyxl",
      "--run", "python3 #{script_path}",
      stdin_data: stdin_data, err: File::NULL,
    )
  end

  def run_py_inline(script, *args)
    out, status = Open3.capture2e("python3", "-c", script, *args)
    return [out, status] if status.success?
    Open3.capture2e(
      "nix-shell", "-p", "python3Packages.openpyxl",
      "--run", "python3 -c #{Shellwords.escape(script)} #{args.map { |a| Shellwords.escape(a) }.join(' ')}",
    )
  end
end

require "shellwords"
require "timeout"
