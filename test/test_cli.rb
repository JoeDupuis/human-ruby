require "minitest/autorun"
require "tempfile"
require "fileutils"
require "open3"
require "pty"
require "timeout"

class TestCLI < Minitest::Test
  BIN = File.expand_path("../bin/human-ruby", __dir__)

  def setup
    @tmp_dir = File.join(__dir__, "..", "tmp")
    Dir.mkdir(@tmp_dir) unless Dir.exist?(@tmp_dir)
  end

  def write_source(code)
    path = File.join(@tmp_dir, "cli_test_#{object_id}_#{rand(10000)}.rb")
    File.write(path, code)
    path
  end

  def assert_valid_xlsx(path, contains: [])
    assert File.exist?(path), "xlsx file not created at #{path}"
    assert File.size(path) > 0, "xlsx file is empty"
    assert_equal "PK\x03\x04".b, File.binread(path, 4), "#{path} is not a zip file"
    return if contains.empty?

    output, status = Open3.capture2("unzip", "-p", path)
    assert status.success?, "failed to unzip xlsx"
    contains.each do |snippet|
      assert_includes output, snippet
    end
  end

  def test_compile_outputs_xlsx_path
    source = write_source("puts 42")
    out_path = File.join(@tmp_dir, "test_out.xlsx")
    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path)
    assert status.success?, "CLI failed: #{output}"
    assert_includes output.strip, "test_out.xlsx"
    assert_valid_xlsx(out_path)
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end

  def test_compile_generates_valid_xlsx
    source = write_source("puts 1 + 2")
    out_path = File.join(@tmp_dir, "test_valid.xlsx")
    Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path)
    assert_valid_xlsx(out_path, contains: ["irep_main", "REGISTERS", "STEPS", "stdout"])
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end

  def test_compile_default_output_is_xlsx_in_cwd
    source = write_source("puts 42")
    basename = File.basename(source, ".rb")
    expected = "./#{basename}.xlsx"
    output, status = Open3.capture2e("ruby", BIN, "compile", source)
    assert status.success?, "CLI failed: #{output}"
    assert_includes output.strip, expected
    assert_valid_xlsx(expected)
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(expected)
  end

  def test_compile_xlsx_with_inputs
    source = write_source('x = gets; puts x')
    out_path = File.join(@tmp_dir, "test_inputs.xlsx")
    Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path, "--inputs", "hello,world")
    assert_valid_xlsx(out_path, contains: ["stdin", "'hello'", "'world'"])
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end

  def test_compile_xlsx_with_optimize_flag
    source = write_source("puts 1 + 2")
    out_path = File.join(@tmp_dir, "test_optimize.xlsx")
    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path, "--optimize")
    assert status.success?, "CLI failed: #{output}"
    assert_valid_xlsx(out_path, contains: ["irep_main", "STEPS"])
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end

  def test_no_command_shows_usage
    output, status = Open3.capture2e("ruby", BIN)
    refute status.success?
    assert_includes output, "Usage:"
  end

  def test_compile_no_source_shows_usage
    output, status = Open3.capture2e("ruby", BIN, "compile")
    refute status.success?
    assert_includes output, "Usage:"
  end

  def test_compile_xlsx_shows_raw_op_column_by_default
    source = write_source("puts 1 + 2")
    out_path = File.join(@tmp_dir, "test_raw_on.xlsx")
    Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path)
    assert_valid_xlsx(out_path, contains: ["<t>Op</t>", "<t>LOADI_1 R2</t>", "<t>SEND R2 :+ n=1</t>"])
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end

  def test_compile_max_stack_depth_sizes_vmstack
    source = write_source("puts 1")
    out_path = File.join(@tmp_dir, "test_depth.xlsx")
    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path, "--max-stack-depth", "4")
    assert status.success?, "CLI failed: #{output}"
    assert_valid_xlsx(out_path, contains: ["max_stack_depth=4"])
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end

  def test_keep_values_preserves_user_typed_formulas_in_editable_cells
    # The human-VM instructs users to type formulas like "=Editable_R3" or
    # '="kwargs_" & MAX(...)' into yellow editable cells. A previous
    # restore_user_values skipped any value starting with "=", which
    # silently dropped those user formulas on --keep-values regen.
    source = write_source("puts 1")
    out_path = File.join(@tmp_dir, "test_keep_user_formulas.xlsx")
    edit_script = File.join(@tmp_dir, "edit_#{object_id}.py")
    verify_script = File.join(@tmp_dir, "verify_#{object_id}.py")

    Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path)
    assert_valid_xlsx(out_path)

    File.write(edit_script, <<~PY)
      from openpyxl import load_workbook
      wb = load_workbook(#{out_path.inspect})
      ws = wb["irep_main"]
      # Locate the Notes column and the first step row below the table header.
      notes_col = None
      first_step_row = None
      for r in range(1, ws.max_row + 1):
          for c in range(1, 10):
              if ws.cell(row=r, column=c).value == "Notes":
                  notes_col = c
                  first_step_row = r + 1
                  break
          if notes_col: break
      assert notes_col, "Notes column not found"
      ws.cell(row=first_step_row, column=notes_col, value="literal-x")
      ws.cell(row=first_step_row + 1, column=notes_col, value='="formula!"')
      # And a formula in R0's Editable cell (column 4, yellow).
      reg_row = None
      for r in range(1, ws.max_row + 1):
          v = ws.cell(row=r, column=1).value
          if isinstance(v, str) and v.startswith("R0"):
              reg_row = r; break
      assert reg_row, "R0 register row not found"
      ws.cell(row=reg_row, column=4, value="=Editable_R0")
      wb.save(#{out_path.inspect})
    PY
    out, status = run_python(edit_script)
    assert status.success?, "edit script failed: #{out}"

    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path, "--keep-values")
    assert status.success?, "regen failed: #{output}"

    File.write(verify_script, <<~PY)
      from openpyxl import load_workbook
      wb = load_workbook(#{out_path.inspect})
      ws = wb["irep_main"]
      notes_col = None
      first_step_row = None
      for r in range(1, ws.max_row + 1):
          for c in range(1, 10):
              if ws.cell(row=r, column=c).value == "Notes":
                  notes_col = c
                  first_step_row = r + 1
                  break
          if notes_col: break
      reg_row = None
      for r in range(1, ws.max_row + 1):
          v = ws.cell(row=r, column=1).value
          if isinstance(v, str) and v.startswith("R0"):
              reg_row = r; break
      print("notes_literal=" + repr(ws.cell(row=first_step_row, column=notes_col).value))
      print("notes_formula=" + repr(ws.cell(row=first_step_row + 1, column=notes_col).value))
      print("reg_formula=" + repr(ws.cell(row=reg_row, column=4).value))
    PY
    out, status = run_python(verify_script)
    assert status.success?, "verify script failed: #{out}"
    assert_includes out, "notes_literal='literal-x'",
      "literal Notes value should survive --keep-values"
    assert_includes out, %{notes_formula='="formula!"'},
      "formula-shaped Notes value should survive --keep-values"
    assert_includes out, "reg_formula='=Editable_R0'",
      "formula in register Editable cell should survive --keep-values"
  ensure
    File.delete(source) if source && File.exist?(source)
    [edit_script, verify_script].each { |p| File.delete(p) if p && File.exist?(p) }
    FileUtils.rm_f(out_path)
  end

  def run_python(script)
    out, status = Open3.capture2e("python3", script)
    return [out, status] if status.success?
    Open3.capture2e("nix-shell", "-p", "python3Packages.openpyxl", "--run", "python3 #{script}")
  end

  def run_pty(*args, timeout: 30)
    output = +""
    child_pid = nil
    status = nil

    PTY.spawn(*args) do |reader, writer, pid|
      child_pid = pid
      writer.close

      Timeout.timeout(timeout) do
        begin
          loop { output << reader.readpartial(4096) }
        rescue EOFError, Errno::EIO
        end
      end

      _, status = Process.wait2(pid)
    ensure
      reader.close if reader && !reader.closed?
      writer.close if writer && !writer.closed?
    end

    [output, status]
  rescue Timeout::Error
    Process.kill("TERM", child_pid) if child_pid
    Process.wait(child_pid) if child_pid
    flunk "PTY command timed out: #{args.join(" ")}\n#{output}"
  rescue Errno::ECHILD, Errno::ESRCH
    flunk "PTY command exited before status could be collected: #{args.join(" ")}\n#{output}"
  end

  def test_compile_overwrites_existing_when_stdin_not_a_tty
    source = write_source("puts 1")
    out_path = File.join(@tmp_dir, "test_existing.xlsx")
    File.write(out_path, "stale-content")
    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path)
    assert status.success?, "CLI failed: #{output}"
    assert_valid_xlsx(out_path)
    refute_includes File.binread(out_path), "stale-content"
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end

  def test_force_overwrites_existing_interactive_output_without_prompt
    source = write_source("puts 1")
    out_path = File.join(@tmp_dir, "test_existing_force.xlsx")
    File.write(out_path, "stale-content")
    output, status = run_pty("ruby", BIN, "compile", source, "-o", out_path, "-f")
    assert status.success?, "CLI failed: #{output}"
    refute_includes output, "Preserve user-edited values?"
    assert_valid_xlsx(out_path)
    refute_includes File.binread(out_path), "stale-content"
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end

  def test_compile_xlsx_hides_raw_op_column_with_flag
    source = write_source("puts 1 + 2")
    out_path = File.join(@tmp_dir, "test_raw_off.xlsx")
    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path, "--no-raw-ops")
    assert status.success?, "CLI failed: #{output}"
    raw = Open3.capture2("unzip", "-p", out_path).first
    refute_includes raw, "<t>Op</t>"
    refute_includes raw, "LOADI_1 R2"
    assert_includes raw, "Set R2 to:"
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end
end
