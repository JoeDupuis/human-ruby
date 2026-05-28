require "minitest/autorun"
require "fileutils"
require "open3"
require "stringio"
require "json"
require "timeout"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "spreadsheet_watcher"
require "human_ruby/extensions"

# Tests for the extension-pause path. Mirrors test_spreadsheet_watcher_stdin
# in shape: drive the watcher's handler directly + exercise the response
# writer + the exit_code branch. We deliberately don't drive the full
# polling loop here — that's covered by the e2e suite.
class TestSpreadsheetWatcherExtension < Minitest::Test
  BIN = File.expand_path("../bin/human-ruby", __dir__)
  EXTENSION_WRITER = File.expand_path("../lib/extension_response_writer.py", __dir__)

  # Stock extensions are required (not loaded) so the registry survives
  # parallel test threads within this class — bin/test runs threads
  # per-test inside one fork, and clearing mid-run would race with
  # other threads' assertions. The unit test in
  # test_human_ruby_extensions.rb owns clear!/clear-state coverage; tests
  # here just consume the live registry.
  Dir[File.expand_path("../lib/extensions/*.rb", __dir__)].sort.each { |f| require f }

  def setup
    @tmp_dir = File.expand_path("../tmp/test_spreadsheet_watcher_extension_#{name}", __dir__)
    FileUtils.mkdir_p(@tmp_dir)
    @input_file = File.join(@tmp_dir, "input.txt")
    File.write(@input_file, "from disk")
    @src = File.join(@tmp_dir, "extension_prog.rb")
    @xlsx = File.join(@tmp_dir, "extension_prog.xlsx")
    File.write(@src, %{puts File.read(#{@input_file.inspect})\n})
    out, status = Open3.capture2e("ruby", BIN, "compile", @src, "-o", @xlsx)
    assert status.success?, "compile failed: #{out}"
  end

  def teardown
    FileUtils.rm_rf(@tmp_dir)
  end

  # --- response writer -----------------------------------------------------

  def test_writer_fills_first_empty_response_row_and_clears_exit_code
    set_exit_code("extension")
    seed_extension_request("File.read", @input_file)
    result = call_writer(response: "hello world", error: "")
    assert result["ok"], "writer returned error: #{result.inspect}"

    state = read_workbook
    assert_equal "hello world", state.fetch("response_row1"),
      "writer must put the response into the first empty Extension_response cell"
    assert_equal "",            state.fetch("error_row1"),
      "writer must leave the error column blank on success (empty string, not nil) so COUNTA stays in lockstep"
    assert_nil state.fetch("exit_code"),
      "writer must clear Exit_code so the watcher exits the pause state"
  end

  def test_writer_records_error_on_failure_path
    set_exit_code("extension")
    seed_extension_request("File.read", "/nope/missing")
    result = call_writer(response: "", error: "Errno::ENOENT: No such file")
    assert result["ok"]
    state = read_workbook
    assert_equal "",                              state["response_row1"]
    assert_equal "Errno::ENOENT: No such file",   state["error_row1"]
    assert_nil state["exit_code"]
  end

  # --- watcher branching ---------------------------------------------------

  def test_exit_code_for_treats_extension_sentinel_as_zero
    watcher = SpreadsheetWatcher.new(@xlsx, stdin: StringIO.new)
    assert_equal 0, watcher.exit_code_for("extension")
    assert_equal 0, watcher.exit_code_for("stdin")
    assert_equal 0, watcher.exit_code_for("")
    assert_equal 7, watcher.exit_code_for("7")
  end

  def test_handle_extension_request_dispatches_to_registered_handler
    out_io = StringIO.new
    err_io = StringIO.new
    watcher = SpreadsheetWatcher.new(
      @xlsx, out: out_io, err: err_io, stdin: StringIO.new,
      reopen_on_stdin: false,
    )
    set_exit_code("extension")
    seed_extension_request("File.read", @input_file)
    assert watcher.send(:handle_extension_request,
                        { "kind" => "File.read", "args" => @input_file }),
      "handle_extension_request returned false: #{err_io.string}"
    state = read_workbook
    assert_equal "from disk", state["response_row1"]
    assert_equal "",           state["error_row1"]
    assert_nil state["exit_code"]
  end

  def test_handle_extension_request_records_handler_exception_as_error
    out_io = StringIO.new
    err_io = StringIO.new
    watcher = SpreadsheetWatcher.new(
      @xlsx, out: out_io, err: err_io, stdin: StringIO.new,
      reopen_on_stdin: false,
    )
    missing = File.join(@tmp_dir, "definitely_missing.txt")
    set_exit_code("extension")
    seed_extension_request("File.read", missing)
    assert watcher.send(:handle_extension_request,
                        { "kind" => "File.read", "args" => missing })
    state = read_workbook
    assert_equal "", state["response_row1"]
    assert_match(/Errno::ENOENT/, state["error_row1"])
  end

  def test_handle_extension_request_records_unregistered_kind_as_error
    out_io = StringIO.new
    err_io = StringIO.new
    watcher = SpreadsheetWatcher.new(
      @xlsx, out: out_io, err: err_io, stdin: StringIO.new,
      reopen_on_stdin: false,
    )
    set_exit_code("extension")
    seed_extension_request("File.read", @input_file)  # kind on sheet doesn't matter — we pass another via the dispatch
    assert watcher.send(:handle_extension_request,
                        { "kind" => "Bogus.method", "args" => "x" }),
      "watcher must not crash on unregistered kind"
    state = read_workbook
    assert_equal "", state["response_row1"]
    assert_match(/no registered extension/, state["error_row1"])
  end

  private

  def call_writer(response:, error:)
    payload = JSON.generate(path: @xlsx, response: response, error: error)
    out, status = Open3.capture2("python3", EXTENSION_WRITER,
                                 stdin_data: payload, err: File::NULL)
    raise "writer failed: #{out}" unless status.success?
    JSON.parse(out)
  end

  def set_exit_code(value)
    script = <<~PY
      import sys, openpyxl
      wb = openpyxl.load_workbook(sys.argv[1])
      dn = wb.defined_names["Exit_code"]
      sheet, coord = next(iter(dn.destinations))
      wb[sheet][coord.replace("$", "")] = #{value.inspect}
      wb.save(sys.argv[1])
    PY
    out, status = Open3.capture2e("python3", "-c", script, @xlsx)
    raise "set_exit_code failed: #{out}" unless status.success?
  end

  def seed_extension_request(kind, args)
    script = <<~PY
      import sys, openpyxl
      from openpyxl.utils import range_boundaries
      wb = openpyxl.load_workbook(sys.argv[1])
      def first_cell(name):
          dn = wb.defined_names[name]
          s, c = next(iter(dn.destinations))
          mc, mr, _, _ = range_boundaries(c.replace("$", ""))
          return wb[s], mc, mr
      ws, c, r = first_cell("Extension_kind"); ws.cell(row=r, column=c, value=sys.argv[2])
      ws, c, r = first_cell("Extension_args"); ws.cell(row=r, column=c, value=sys.argv[3])
      wb.save(sys.argv[1])
    PY
    out, status = Open3.capture2e("python3", "-c", script, @xlsx, kind, args)
    raise "seed_extension_request failed: #{out}" unless status.success?
  end

  def read_workbook
    script = <<~PY
      import sys, json, openpyxl
      from openpyxl.utils import range_boundaries
      wb = openpyxl.load_workbook(sys.argv[1])
      def first_cell(name):
          dn = wb.defined_names[name]
          s, c = next(iter(dn.destinations))
          mc, mr, _, _ = range_boundaries(c.replace("$", ""))
          return wb[s], mc, mr
      ec_ws, ec_col, ec_row = first_cell("Exit_code")
      resp_ws, resp_col, resp_row = first_cell("Extension_response")
      err_ws, err_col, err_row = first_cell("Extension_error")
      out = {
        "response_row1": resp_ws.cell(row=resp_row, column=resp_col).value or "",
        "error_row1":    err_ws.cell(row=err_row, column=err_col).value or "",
        "exit_code":     ec_ws.cell(row=ec_row, column=ec_col).value,
      }
      print(json.dumps(out))
    PY
    out, status = Open3.capture2e("python3", "-c", script, @xlsx)
    raise "read_workbook failed: #{out}" unless status.success?
    JSON.parse(out)
  end
end
