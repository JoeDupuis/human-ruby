require "minitest/autorun"
require "tempfile"
require "fileutils"
require "open3"
require "pty"
require "timeout"

class TestCLI < Minitest::Test
  BIN = File.expand_path("../bin/human-ruby", __dir__)

  def setup
    @tmp_dir = File.expand_path("../tmp/test_cli_#{name}", __dir__)
    FileUtils.mkdir_p(@tmp_dir)
  end

  def teardown
    FileUtils.rm_rf(@tmp_dir)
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
    source = write_source('puts ARGV[0]; puts ARGV[1]')
    out_path = File.join(@tmp_dir, "test_inputs.xlsx")
    Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path, "--inputs", "hello,world")
    assert_valid_xlsx(out_path, contains: ["ARGV", "'hello'", "'world'", "obj_argv"])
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

  def test_run_streams_stdout_and_exits_when_callstack_empties
    # `human-ruby run program.rb` should behave like `ruby program.rb`:
    # compile, hand the workbook to the user, then stream any rows the
    # user types into the `stdout` sheet to actual stdout, and exit once
    # main is popped (CallStack `irep` column emptied). We simulate the
    # user with openpyxl saves.
    source = write_source("puts 'hello'; puts 1 + 2")
    out_path = File.join(@tmp_dir, "test_run_stream.xlsx")
    edit_script = File.join(@tmp_dir, "run_edit_#{object_id}.py")

    pid = nil
    reader = nil
    captured = +""
    begin
      reader, writer = IO.pipe
      pid = Process.spawn("ruby", BIN, "run", source, "-o", out_path, "--no-open", "--verbose",
                         out: writer, err: writer)
      writer.close

      reader_thread = Thread.new { reader.each_line { |l| captured << l } }

      # Wait for compile to finish — `--verbose` prints the ready banner.
      Timeout.timeout(30) do
        sleep 0.2 until File.exist?(out_path) && captured.include?("workbook ready")
      end

      File.write(edit_script, <<~PY)
        import time
        from openpyxl import load_workbook
        path = #{out_path.inspect}

        def write_stdout_row(idx, value):
            wb = load_workbook(path)
            sd_first = int(wb.defined_names["Stdout_first_data_row"].value)
            wb["stdout"].cell(row=sd_first + idx, column=1, value=value)
            wb.save(path)

        def clear_callstack():
            wb = load_workbook(path)
            dest = next(iter(wb.defined_names["CallStack_irep"].destinations))
            sheet_title, cell_ref = dest
            ws = wb[sheet_title]
            for col in ws[cell_ref]:
                for cell in (col if isinstance(col, tuple) else (col,)):
                    cell.value = None
            wb.save(path)

        write_stdout_row(0, 'hello')
        time.sleep(1.2)
        write_stdout_row(1, '3')
        time.sleep(1.2)
        clear_callstack()
      PY
      out, status = run_python(edit_script)
      assert status.success?, "edit script failed: #{out}"

      Timeout.timeout(15) { Process.wait(pid) }
      pid = nil
      reader_thread.join(2)
    ensure
      Process.kill("TERM", pid) if pid
      Process.wait(pid) if pid rescue nil
      reader&.close
      File.delete(source) if source && File.exist?(source)
      File.delete(edit_script) if File.exist?(edit_script)
      FileUtils.rm_f(out_path)
    end

    assert_includes captured, "hello\n", "stdout sheet 'hello' row should reach actual stdout"
    assert_includes captured, "3\n", "stdout sheet '3' row should reach actual stdout"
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
          v = ws.cell(row=r, column=2).value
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
          v = ws.cell(row=r, column=2).value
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

  def test_keep_values_preserves_objectheap_class_column
    # ObjectHeap column D (class) auto-fills via VLOOKUP from earlier
    # rows of the same obj_id, but the FIRST row of each obj_id requires
    # the human to type the class literally (e.g. "Proc", "Class"). On
    # --keep-values regen, that literal must survive — otherwise the
    # VLOOKUP cascades to "" for every row of that obj_id, and the
    # idempotent-skip detection re-renders sub-step "Xd" as an unmet
    # write instead of a purple skip.
    # Use a program that creates an ObjectHeap (a class triggers it).
    source = write_source("class A; end\nA")
    out_path = File.join(@tmp_dir, "test_keep_class_col.xlsx")
    edit_script = File.join(@tmp_dir, "edit_class_#{object_id}.py")
    verify_script = File.join(@tmp_dir, "verify_class_#{object_id}.py")

    Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path)
    assert_valid_xlsx(out_path)

    File.write(edit_script, <<~PY)
      from openpyxl import load_workbook
      wb = load_workbook(#{out_path.inspect})
      ws = wb["ObjectHeap"]
      # Find the first EMPTY data row (col A blank below the header)
      # and write a Proc row there.
      data_start = None
      for r in range(1, ws.max_row + 1):
          if ws.cell(row=r, column=2).value == "key":
              data_start = r + 1; break
      assert data_start, "ObjectHeap data start not found"
      target = None
      for r in range(data_start, ws.max_row + 1):
          if not ws.cell(row=r, column=1).value:
              target = r; break
      assert target, "no empty ObjectHeap row found"
      ws.cell(row=target, column=1, value="proc_test_99")
      ws.cell(row=target, column=2, value="(role)")
      ws.cell(row=target, column=3, value="lambda")
      ws.cell(row=target, column=4, value="Proc")
      wb.save(#{out_path.inspect})
    PY
    out, status = run_python(edit_script)
    assert status.success?, "edit script failed: #{out}"

    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path, "--keep-values")
    assert status.success?, "regen failed: #{output}"

    File.write(verify_script, <<~PY)
      from openpyxl import load_workbook
      wb = load_workbook(#{out_path.inspect})
      ws = wb["ObjectHeap"]
      for r in range(1, ws.max_row + 1):
          if ws.cell(row=r, column=1).value == "proc_test_99":
              print("class_col=" + repr(ws.cell(row=r, column=4).value))
              break
      else:
          print("ROW_NOT_FOUND")
    PY
    out, status = run_python(verify_script)
    assert status.success?, "verify script failed: #{out}"
    assert_includes out, "class_col='Proc'",
      "user-typed 'Proc' in ObjectHeap class column should survive --keep-values"
  ensure
    File.delete(source) if source && File.exist?(source)
    [edit_script, verify_script].each { |p| File.delete(p) if p && File.exist?(p) }
    FileUtils.rm_f(out_path)
  end

  def run_python(script)
    Open3.capture2e("python3", script)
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

  def test_compile_xlsx_orders_registers_next_to_values_and_hides_debug_address
    source = write_source("puts 1 + 2")
    normal_path = File.join(@tmp_dir, "test_register_order.xlsx")
    hidden_path = File.join(@tmp_dir, "test_register_order_hidden.xlsx")
    verify_script = File.join(@tmp_dir, "verify_register_order_#{object_id}.py")

    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", normal_path)
    assert status.success?, "CLI failed: #{output}"
    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", hidden_path, "--hide-debug")
    assert status.success?, "CLI failed: #{output}"

    File.write(verify_script, <<~PY)
      from openpyxl import load_workbook

      def register_header(ws):
          for r in range(1, ws.max_row + 1):
              if ws.cell(row=r, column=1).value == "REGISTERS":
                  return r + 1
          raise AssertionError("REGISTERS header not found")

      normal = load_workbook(#{normal_path.inspect}, data_only=False)["irep_main"]
      normal_header = register_header(normal)
      print("normal_header=" + repr([normal.cell(row=normal_header, column=c).value for c in range(1, 5)]))
      print("normal_r0=" + repr([normal.cell(row=normal_header + 1, column=c).value for c in range(1, 5)]))
      normal_r0_row = normal_header + 1
      assert normal.defined_names["Editable_R0"].attr_text == f"irep_main!$D${normal_r0_row}"
      assert normal.parent.defined_names["nav_irep_main_initial"].attr_text.startswith(f"irep_main!$C${normal_r0_row}:$C$")
      nav_reg_links = [
          cell.value
          for row in normal.iter_rows()
          for cell in row
          if isinstance(cell.value, str) and '→ R' in cell.value
      ]
      assert nav_reg_links, "no NAV_REG links found"
      assert all("!D" in link for link in nav_reg_links), nav_reg_links

      hidden = load_workbook(#{hidden_path.inspect}, data_only=False)["irep_main"]
      hidden_header = register_header(hidden)
      print("hidden_header=" + repr([hidden.cell(row=hidden_header, column=c).value for c in range(1, 5)]))
      print("hidden_r0=" + repr([hidden.cell(row=hidden_header + 1, column=c).value for c in range(1, 5)]))
      hidden_r0_row = hidden_header + 1
      assert hidden.defined_names["Editable_R0"].attr_text == f"irep_main!$D${hidden_r0_row}"
      assert hidden.parent.defined_names["nav_irep_main_initial"].attr_text.startswith(f"irep_main!$C${hidden_r0_row}:$C$")
      hidden_nav_reg_links = [
          cell.value
          for row in hidden.iter_rows()
          for cell in row
          if isinstance(cell.value, str) and '→ R' in cell.value
      ]
      assert hidden_nav_reg_links, "no hidden NAV_REG links found"
      assert all("!D" in link for link in hidden_nav_reg_links), hidden_nav_reg_links
    PY

    out, status = run_python(verify_script)
    assert status.success?, "verify script failed: #{out}"
    assert_includes out, "normal_header=['Address', 'Reg', 'Initial', 'Editable']"
    assert_includes out, "normal_r0=['=IFERROR(INDEX(CallStack_base,"
    assert_includes out, "'R0 (self)'"
    assert_includes out, "hidden_header=[None, 'Reg', 'Initial', 'Editable']"
    assert_includes out, "hidden_r0=[None, 'R0 (self)', '=IFERROR(INDEX(VMStack_editable,"
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(normal_path)
    FileUtils.rm_f(hidden_path)
    File.delete(verify_script) if verify_script && File.exist?(verify_script)
  end

  def test_compile_xlsx_names_steps_links_header_after_hidden_reference_column
    source = write_source("def greet; end")
    raw_path = File.join(@tmp_dir, "test_steps_links_header_raw.xlsx")
    no_raw_path = File.join(@tmp_dir, "test_steps_links_header_no_raw.xlsx")
    verify_script = File.join(@tmp_dir, "verify_steps_links_header_#{object_id}.py")

    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", raw_path)
    assert status.success?, "CLI failed: #{output}"
    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", no_raw_path, "--no-raw-ops")
    assert status.success?, "CLI failed: #{output}"

    File.write(verify_script, <<~PY)
      from openpyxl import load_workbook
      from openpyxl.utils import get_column_letter

      def assert_links_header(path):
          ws = load_workbook(path, data_only=False)["irep_main"]
          for r in range(1, ws.max_row + 1):
              for c in range(1, ws.max_column + 1):
                  if ws.cell(row=r, column=c).value == "Notes":
                      hidden_col = c + 1
                      spacer_col = c + 2
                      links_col = c + 3
                      notes_letter = get_column_letter(c)
                      hidden_letter = get_column_letter(hidden_col)
                      spacer_letter = get_column_letter(spacer_col)
                      assert ws.column_dimensions[notes_letter].width >= 32, ws.column_dimensions[notes_letter].width
                      assert ws.column_dimensions[hidden_letter].hidden, hidden_letter
                      assert ws.cell(row=r, column=hidden_col).value is None
                      assert not ws.column_dimensions[spacer_letter].hidden, spacer_letter
                      spacer_fill = ws.cell(row=r, column=spacer_col).fill.fgColor.rgb
                      assert isinstance(spacer_fill, str) and spacer_fill.endswith("000000"), spacer_fill
                      assert ws.cell(row=r, column=links_col).value == "Links"
                      return ws, links_col
          raise AssertionError("Notes header not found")

      def assert_select_values_live_in_helper_columns(ws, links_col):
          select_col = links_col + 1
          goto_col = links_col + 2
          found = False
          for r in range(1, ws.max_row + 1):
              link = ws.cell(row=r, column=links_col).value
              select = ws.cell(row=r, column=select_col).value
              goto = ws.cell(row=r, column=goto_col).value
              if isinstance(select, str) and "→ select values" in select:
                  found = True
                  assert link is None
                  assert isinstance(goto, str) and "HYPERLINK" in goto
                  assert "→ select values" not in goto
          assert found, "no select-values helper cell found"

      raw_ws, raw_links_col = assert_links_header(#{raw_path.inspect})
      no_raw_ws, no_raw_links_col = assert_links_header(#{no_raw_path.inspect})
      assert_select_values_live_in_helper_columns(raw_ws, raw_links_col)
      assert_select_values_live_in_helper_columns(no_raw_ws, no_raw_links_col)
    PY

    out, status = run_python(verify_script)
    assert status.success?, "verify script failed: #{out}"
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(raw_path)
    FileUtils.rm_f(no_raw_path)
    File.delete(verify_script) if verify_script && File.exist?(verify_script)
  end

  def test_callstack_new_frame_cell_links_stay_on_row_after_irep_is_set
    source = write_source("def greet; 1; end\ngreet\n")
    out_path = File.join(@tmp_dir, "test_callstack_new_frame_links.xlsx")
    verify_script = File.join(@tmp_dir, "verify_callstack_new_frame_links_#{object_id}.py")

    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path)
    assert status.success?, "CLI failed: #{output}"

    File.write(verify_script, <<~PY)
      from openpyxl import load_workbook

      ws = load_workbook(#{out_path.inspect}, data_only=False)["irep_main"]
      notes_col = None
      for r in range(1, ws.max_row + 1):
          for c in range(1, ws.max_column + 1):
              if ws.cell(row=r, column=c).value == "Notes":
                  notes_col = c
                  break
          if notes_col:
              break
      assert notes_col, "Notes header not found"

      desc_col = notes_col - 3
      links_col = notes_col + 3
      # frame_id sources from the monotonic counter; the description carries
      # that hint. base_offset still anchors on the caller.
      detectors = {
          "frame_id": "frame_id (from NextFrameId",
          "irep": "irep:",
          "base_offset": "base_offset (last ready",
          "return_into_reg": "return_into_reg:",
      }
      formulas = {}
      for r in range(1, ws.max_row + 1):
          desc = ws.cell(row=r, column=desc_col).value
          if not isinstance(desc, str):
              continue
          for key, needle in detectors.items():
              if needle in desc and "column" not in desc:
                  formulas[key] = ws.cell(row=r, column=links_col).value

      missing = [k for k in detectors if k not in formulas]
      assert not missing, f"missing CallStack field rows: {missing}"

      # frame_id / irep use the COUNTA next-row anchor (no `-1` adjustment).
      # base_offset / return_into_reg use the MATCH-anchored row expression
      # (`MATCH(...)+first_data_row-1, COUNTA(...)+first_data_row`) so they
      # target the new row regardless of whether irep has been typed yet.
      assert "CallStack_first_data_row)" in formulas["frame_id"], formulas["frame_id"]
      assert "CallStack_first_data_row)" in formulas["irep"], formulas["irep"]
      assert "CallStack_first_data_row - 1" not in formulas["frame_id"], formulas["frame_id"]
      assert "CallStack_first_data_row - 1" not in formulas["irep"], formulas["irep"]
      assert "CallStack_first_data_row - 1," in formulas["base_offset"], formulas["base_offset"]
      assert "CallStack_first_data_row - 1," in formulas["return_into_reg"], formulas["return_into_reg"]
      print("base_link=" + formulas["base_offset"])
      print("return_link=" + formulas["return_into_reg"])
    PY

    out, status = run_python(verify_script)
    assert status.success?, "verify script failed: #{out}"
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
    File.delete(verify_script) if verify_script && File.exist?(verify_script)
  end

  def test_callstack_resume_link_errors_on_invalid_parked_at_step
    source = write_source("def greet; 1; end\ngreet\n")
    out_path = File.join(@tmp_dir, "test_callstack_resume_error.xlsx")
    verify_script = File.join(@tmp_dir, "verify_callstack_resume_error_#{object_id}.py")

    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path)
    assert status.success?, "CLI failed: #{output}"

    File.write(verify_script, <<~PY)
      from openpyxl import load_workbook

      wb = load_workbook(#{out_path.inspect}, data_only=False)
      ws = wb["CallStack"]

      from openpyxl.utils import get_column_letter
      header_row = None
      link_col = None
      for r in range(1, ws.max_row + 1):
          for c in range(1, ws.max_column + 1):
              if ws.cell(row=r, column=c).value == "resume_link":
                  header_row = r
                  link_col = c
                  break
          if header_row:
              break
      assert header_row, "resume_link header not found"
      link_letter = get_column_letter(link_col)

      g_formulas = [
          ws.cell(row=r, column=link_col).value
          for r in range(header_row + 1, ws.max_row + 1)
          if isinstance(ws.cell(row=r, column=link_col).value, str)
          and "Nav_callstack_row" in ws.cell(row=r, column=link_col).value
      ]
      assert g_formulas, "no resume_link formulas found"
      for f in g_formulas:
          assert "ISNUMBER(--E" in f, f
          assert '"ERROR"' in f, f

      first_g = header_row + 1
      cf_ranges = []
      for cf in ws.conditional_formatting:
          ranges = str(cf.sqref)
          for rule in cf.rules:
              if rule.formula == ['"ERROR"']:
                  cf_ranges.append(ranges)
      assert cf_ranges, "no ERROR conditional-formatting rule on CallStack"
      assert any(rng.startswith(f"{link_letter}{first_g}") for rng in cf_ranges), cf_ranges
    PY

    out, status = run_python(verify_script)
    assert status.success?, "verify script failed: #{out}"
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
    File.delete(verify_script) if verify_script && File.exist?(verify_script)
  end

  def test_step_jump_links_target_value_column
    source = write_source("if rand > 0\n  puts 1\nelse\n  puts 2\nend\n")
    raw_path = File.join(@tmp_dir, "test_step_jump_links_raw.xlsx")
    no_raw_path = File.join(@tmp_dir, "test_step_jump_links_no_raw.xlsx")
    verify_script = File.join(@tmp_dir, "verify_step_jump_links_#{object_id}.py")

    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", raw_path)
    assert status.success?, "CLI failed: #{output}"
    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", no_raw_path, "--no-raw-ops")
    assert status.success?, "CLI failed: #{output}"

    File.write(verify_script, <<~PY)
      from openpyxl import load_workbook

      def steps_columns(ws):
          for r in range(1, ws.max_row + 1):
              for c in range(1, ws.max_column + 1):
                  if ws.cell(row=r, column=c).value == "Notes":
                      return r, c - 1, c + 3
          raise AssertionError("STEPS Notes header not found")

      def step_link_formulas(path):
          ws = load_workbook(path, data_only=False)["irep_main"]
          header_row, value_col, links_col = steps_columns(ws)
          formulas = []
          for r in range(header_row + 1, ws.max_row + 1):
              marker = ws.cell(row=r, column=1).value
              if marker in (None, ""):
                  break
              value = ws.cell(row=r, column=value_col).value
              link = ws.cell(row=r, column=links_col).value
              assert not (isinstance(value, str) and "HYPERLINK" in value and "→ step" in value), value
              # The frame-entry resume row also links to a step's value column,
              # but it is a purple skip by default (yellow only via CF when the
              # frame actually parked here) and its link is blank in that
              # steady state. Its contract is covered by
              # TestCompiledFormulas#test_frame_entry_resume_step_has_no_link_when_purple,
              # so exclude it from this always-yellow JMP-link assertion.
              if isinstance(link, str) and "CallStack_parked_at" in link:
                  continue
              if isinstance(link, str) and "HYPERLINK" in link and "→ step" in link:
                  assert value == "x", f"row {r} Value should be x, got {value!r}"
                  # Conditional-jump links are purple by default (single-step
                  # continue) and CF-flip to yellow only on the multi-step
                  # skip branch; that color contract is owned by
                  # TestCompiledFormulas#test_conditional_jump_continue_branch_is_purple_skip_with_no_link.
                  # Here we only pin the link target column (value col, not A).
                  formulas.append(link)
          assert formulas, f"no step jump hyperlinks found in {path}"
          return formulas

      raw = step_link_formulas(#{raw_path.inspect})
      no_raw = step_link_formulas(#{no_raw_path.inspect})
      # Jump links target the step's Value column. The dedicated Type column
      # pushed Value one to the right: raw-ops E->F, no-raw-ops D->E.
      assert any("#'irep_main'!F" in f for f in raw), raw
      assert all("#'irep_main'!A" not in f for f in raw), raw
      assert any("#'irep_main'!E" in f for f in no_raw), no_raw
      assert all("#'irep_main'!A" not in f for f in no_raw), no_raw
    PY

    out, status = run_python(verify_script)
    assert status.success?, "verify script failed: #{out}"
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(raw_path)
    FileUtils.rm_f(no_raw_path)
    File.delete(verify_script) if verify_script && File.exist?(verify_script)
  end

  def test_cross_sheet_resume_links_target_registered_value_column
    source = write_source("def greet; 1; end\ngreet\n")
    out_path = File.join(@tmp_dir, "test_cross_sheet_value_links.xlsx")
    verify_script = File.join(@tmp_dir, "verify_cross_sheet_value_links_#{object_id}.py")

    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path)
    assert status.success?, "CLI failed: #{output}"

    File.write(verify_script, <<~PY)
      import xml.etree.ElementTree as ET
      import zipfile
      from openpyxl import load_workbook

      with zipfile.ZipFile(#{out_path.inspect}) as zf:
          xml = zf.read("xl/workbook.xml")
      root = ET.fromstring(xml)
      ns = {"x": "http://schemas.openxmlformats.org/spreadsheetml/2006/main"}
      names = {
          el.attrib["name"]: "".join(el.itertext())
          for el in root.findall(".//x:definedName", ns)
      }

      assert "Registry_IREPs" in names and ":$F$" in names["Registry_IREPs"], names.get("Registry_IREPs")
      assert "Registry_IREPs, 6" in names["Nav_back_active_frame"], names["Nav_back_active_frame"]
      callstack_nav = [v for k, v in names.items() if k.startswith("Nav_callstack_row")]
      assert callstack_nav, "no CallStack row nav names found"
      assert all("Registry_IREPs, 6" in v for v in callstack_nav), callstack_nav

      wb = load_workbook(#{out_path.inspect}, data_only=False)
      def steps_columns(ws):
          for r in range(1, ws.max_row + 1):
              for c in range(1, ws.max_column + 1):
                  if ws.cell(row=r, column=c).value == "Notes":
                      return r, c - 1, c + 3
          raise AssertionError(f"STEPS Notes header not found in {ws.title}")

      object_heap_links = [
          cell.value
          for row in wb["ObjectHeap"].iter_rows()
          for cell in row
          if isinstance(cell.value, str) and "Registry_IREPs, 6" in cell.value
      ]
      assert object_heap_links, "ObjectHeap irep links should use Registry_IREPs column 6"

      irep_links = [
          cell.value
          for sn in wb.sheetnames if sn.startswith("irep_")
          for row in wb[sn].iter_rows()
          for cell in row
          if isinstance(cell.value, str) and "Registry_IREPs, 6" in cell.value
      ]
      assert irep_links, "irep sheet resume/child links should use Registry_IREPs column 6"

      for sheet_name in ("irep_main", "irep_greet"):
          ws = wb[sheet_name]
          header_row, value_col, links_col = steps_columns(ws)
          for r in range(header_row + 1, ws.max_row + 1):
              marker = ws.cell(row=r, column=1).value
              if marker in (None, ""):
                  break
              value = ws.cell(row=r, column=value_col).value
              link = ws.cell(row=r, column=links_col).value
              assert not (isinstance(value, str) and "HYPERLINK" in value), (
                  f"{sheet_name} row {r} has hyperlink in Value: {value}"
              )
              if isinstance(link, str) and "Registry_IREPs, 6" in link:
                  assert value == "x", f"{sheet_name} row {r} Value should be x, got {value!r}"
    PY

    out, status = run_python(verify_script)
    assert status.success?, "verify script failed: #{out}"
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
    File.delete(verify_script) if verify_script && File.exist?(verify_script)
  end

  def test_empty_step_value_cells_use_x_placeholder
    source = write_source("def greet; 1; end\ngreet\n")
    raw_path = File.join(@tmp_dir, "test_step_value_x_raw.xlsx")
    no_raw_path = File.join(@tmp_dir, "test_step_value_x_no_raw.xlsx")
    verify_script = File.join(@tmp_dir, "verify_step_value_x_#{object_id}.py")

    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", raw_path)
    assert status.success?, "CLI failed: #{output}"
    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", no_raw_path, "--no-raw-ops")
    assert status.success?, "CLI failed: #{output}"

    File.write(verify_script, <<~PY)
      from openpyxl import load_workbook

      # Every step row (including inert "leave blank" rows) must carry an
      # `x` marker in the Value column — gives the user something to paste
      # into Notes, and matches what the executor reads when it stamps
      # value→Notes verbatim. The link is dropped in the steady state for
      # inert rows so the `x` can't be misdirected into the target cell.
      def is_inert(desc):
          return isinstance(desc, str) and "(leave blank" in desc

      def assert_step_values_filled(path):
          ws = load_workbook(path, data_only=False)["irep_main"]
          header_row = value_col = None
          for r in range(1, ws.max_row + 1):
              for c in range(1, ws.max_column + 1):
                  if ws.cell(row=r, column=c).value == "Notes":
                      header_row = r
                      value_col = c - 1
                      break
              if header_row:
                  break
          assert header_row and value_col, "STEPS Value header not found"

          # Layout: Description, Type, Value, Notes — Description is two cols
          # left of Value (the Type glyph column sits between them).
          desc_col = value_col - 2
          checked = 0
          saw_x = False
          saw_inert_x = False
          for r in range(header_row + 1, ws.max_row + 1):
              marker = ws.cell(row=r, column=1).value
              if marker in (None, ""):
                  break
              desc = ws.cell(row=r, column=desc_col).value
              value = ws.cell(row=r, column=value_col).value
              assert value not in (None, ""), f"empty Value cell at row {r}"
              if is_inert(desc):
                  assert value == "x", (
                      f"inert step at row {r} must carry the standard 'x' "
                      f"marker, got {value!r} (description: {desc!r})"
                  )
                  saw_inert_x = True
              else:
                  saw_x = saw_x or value == "x"
              checked += 1
          assert checked, "no step rows checked"
          assert saw_x, "no x placeholder found"
          assert saw_inert_x, (
              "expected at least one inert 'leave blank' row in `def greet; 1; end; greet` "
              "(the SEND ritual's proc_id substep) — none found"
          )

      assert_step_values_filled(#{raw_path.inspect})
      assert_step_values_filled(#{no_raw_path.inspect})
    PY

    out, status = run_python(verify_script)
    assert status.success?, "verify script failed: #{out}"
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(raw_path)
    FileUtils.rm_f(no_raw_path)
    File.delete(verify_script) if verify_script && File.exist?(verify_script)
  end

  def test_compile_with_require_loads_extension_and_builds_extension_sheet
    ext = File.join(@tmp_dir, "ext.rb")
    File.write(ext, <<~RUBY)
      require "human_ruby/extensions"
      HumanRuby::Extensions.register(
        receiver: "ENV", method: :fetch, arity: 1
      ) { |args| ENV.fetch(args[0], "") }
    RUBY

    source = write_source('puts ENV.fetch("PATH")')
    out_path = File.join(@tmp_dir, "with_require.xlsx")
    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path, "-r", ext)
    assert status.success?, "CLI failed: #{output}"
    assert_valid_xlsx(out_path, contains: ["extension", "Extension_kind", "Crash"])
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end

  def test_compile_with_require_aborts_when_file_missing
    source = write_source("puts 1")
    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-r",
                                     File.join(@tmp_dir, "definitely_not_here.rb"))
    refute status.success?
    assert_match(/file not found/i, output)
  ensure
    File.delete(source) if source && File.exist?(source)
  end

  def test_compile_loads_stock_file_read_extension_into_workbook
    source = write_source('puts File.read("./Gemfile")')
    out_path = File.join(@tmp_dir, "stock_extension.xlsx")
    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path)
    assert status.success?, "CLI failed: #{output}"
    assert_valid_xlsx(out_path, contains: ["extension", "Extension_kind", "Crash", "File.read"])
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end
end
