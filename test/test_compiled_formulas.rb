require "minitest/autorun"
require "fileutils"
require "open3"

# Structural tests for the compiled workbook: compile a program, then
# assert on the emitted XML, defined names, formula text, conditional
# formatting rules, and cell fills. These do NOT execute the program —
# they only check that the spreadsheet generator produced the right shape.
# For end-to-end execution see test/test_e2e_run.rb.
class TestCompiledFormulas < Minitest::Test
  BIN = File.expand_path("../bin/human-ruby", __dir__)
  DEMO = File.expand_path("../examples/talk_demo.rb", __dir__)

  def setup
    @tmp_dir = File.expand_path("../tmp", __dir__)
    FileUtils.mkdir_p(@tmp_dir)
    @out_path = File.join(@tmp_dir, "talk_demo_e2e.xlsx")
  end

  def teardown
    FileUtils.rm_f(@out_path)
  end

  def test_talk_demo_compiles_and_emits_expected_v2_sheets
    output, status = Open3.capture2e("ruby", BIN, "compile", DEMO, "-o", @out_path)
    assert status.success?, "CLI failed compiling talk_demo.rb: #{output}"

    assert File.exist?(@out_path), "xlsx not created at #{@out_path}"
    assert_equal "PK\x03\x04".b, File.binread(@out_path, 4), "output is not a zip file"

    workbook_xml, status = Open3.capture2("unzip", "-p", @out_path, "xl/workbook.xml")
    assert status.success?, "failed to read workbook.xml from xlsx"

    expected_tabs = [
      "VMStack",
      "irep_main",
      "irep_class Counter",
      "irep_Counter#initialize",
      "irep_Counter#bump",
      "irep_repeat",
      "CallStack",
      "_Registry",
      "ObjectHeap",
      "SymbolPool",
      "stdout"
    ]
    expected_tabs.each do |tab|
      assert_includes workbook_xml, %(name="#{tab}"), "workbook missing sheet tab #{tab.inspect}"
    end

    assert_match(/state="hidden"[^>]*name="_Registry"|name="_Registry"[^>]*state="hidden"/, workbook_xml,
                 "_Registry sheet should be hidden")

    full_xml, status = Open3.capture2("unzip", "-p", @out_path)
    assert status.success?, "failed to read xlsx contents"

    %w[irep_main REGISTERS STEPS :bump :repeat].each do |snippet|
      assert_includes full_xml, snippet, "xlsx missing expected content #{snippet.inspect}"
    end
  end

  def test_talk_demo_emits_v2_formulas_and_named_ranges
    output, status = Open3.capture2e("ruby", BIN, "compile", DEMO, "-o", @out_path)
    assert status.success?, "CLI failed compiling talk_demo.rb: #{output}"

    workbook_xml, status = Open3.capture2("unzip", "-p", @out_path, "xl/workbook.xml")
    assert status.success?

    %w[
      VMStack_addr VMStack_label VMStack_editable VMStack_returning
      CallStack_frame_id CallStack_irep CallStack_base
      Registry_IREPs Editable_R0
    ].each do |name|
      assert_match(/<definedName[^>]*name="#{Regexp.escape(name)}"/, workbook_xml,
                   "workbook missing defined name #{name}")
    end

    full_xml, status = Open3.capture2("unzip", "-p", @out_path)
    assert status.success?

    [
      "MATCH(MAX(CallStack_frame_id), CallStack_frame_id, 0)",
      "VLOOKUP(INDEX(CallStack_irep,",
      "INDIRECT(",
      "Editable_R",
      "HYPERLINK(",
      'ADDRESS(ROW(), 3, 4, TRUE, "ObjectHeap")'
    ].each do |snippet|
      assert_includes full_xml, snippet, "xlsx missing expected formula fragment #{snippet.inspect}"
    end
  end

  def test_enter_argc_placeholder_resolves_to_actual_column
    # The ENTER opcode references the SEND step's hidden argc cell on the
    # caller's irep sheet via INDIRECT("'irep_<caller>'!<COL><row>"). The
    # column letter must match where extract_argc_from_signature actually
    # places the value — which shifts when we add/remove visible columns.
    # Default raw-ops mode currently puts argc at column G; non-raw-ops at F.
    output, status = Open3.capture2e("ruby", BIN, "compile", DEMO, "-o", @out_path)
    assert status.success?, "CLI failed compiling talk_demo.rb: #{output}"

    full_xml, status = Open3.capture2("unzip", "-p", @out_path)
    assert status.success?

    refute_includes full_xml, "{{ARGC_COL}}",
      "{{ARGC_COL}} placeholder must be substituted before save"
    # The ENTER argc lookup uses LARGE(CallStack_ready_fid, 2) to find the
    # caller (second-largest ready frame_id). Monotonic frame_ids broke the
    # old `MAX(frame_id)-1` arithmetic (active=7 doesn't imply caller=6).
    # After the caller_irep is interpolated, the column letter follows as
    # "'!<COL>". Default raw-ops mode → argc at col G.
    # `[^<]` keeps the match within a single formula's text content
    # (cell formulas can't contain `<` — those start XML tags).
    assert_match(%r{LARGE\(CallStack_ready_fid, 2\)[^<]+?'!G"}, full_xml,
      "ENTER's argc lookup should reference column G in default raw-ops mode")
    refute_match(%r{LARGE\(CallStack_ready_fid, 2\)[^<]+?'!F"}, full_xml,
      "ENTER must not reference column F in default raw-ops mode (Notes lives there)")
  end

  def test_set_and_clear_steps_flip_to_purple_skip_when_already_correct
    output, status = Open3.capture2e("ruby", BIN, "compile", DEMO, "-o", @out_path)
    assert status.success?, "CLI failed compiling talk_demo.rb: #{output}"

    full_xml, status = Open3.capture2("unzip", "-p", @out_path)
    assert status.success?

    # `Set Rn to:` steps become a conditional description that renders the
    # action OR a "continue to next step" sentence, guarded by NOT(ISBLANK)
    # so a blank register is never mistaken for an already-zero one.
    assert_includes full_xml, "IF(AND(NOT(ISBLANK(",
      "Set steps should be rewritten to the idempotent-skip =IF formula"
    # `Clear Rn.` steps flip on emptiness.
    assert_includes full_xml, "is already empty &#8212; continue to next step",
      "Clear steps should render the already-empty skip sentence"
    assert_includes full_xml, 'already holds " &amp; ',
      "Set skip sentence should splice the live value via concatenation"
    # The "already correct" test must be type-tolerant: a register holding
    # the boolean FALSE has to match a value cell rendering the text
    # "false" (and 5 vs "5"). Brittle `reg=val` would miss those, so pin
    # the LOWER(...&"")=LOWER(...&"") shape.
    assert_match(/LOWER\(\$[A-Z]+\$\d+&amp;""\)=LOWER\(\$[A-Z]+\$\d+&amp;""\)/, full_xml,
      "Set idempotence must compare values text-coerced (boolean/number duality)")

    # The runtime tint comes from an expression conditional-format rule, the
    # same mechanism the IN SYNC / ERROR banners use.
    cf_xml, status = Open3.capture2("unzip", "-p", @out_path, "xl/worksheets/sheet3.xml")
    assert status.success?
    assert_match(/<cfRule type="expression"[^>]*><formula>ISBLANK\(/, cf_xml,
      "Clear steps need an ISBLANK expression rule on irep_main")
    assert_match(/<cfRule type="expression"[^>]*><formula>AND\(NOT\(ISBLANK\(/, cf_xml,
      "Set steps need an AND(NOT(ISBLANK(...)),...=...) expression rule on irep_main")

    # The SEND/EXEC ritual's `parked_at_step: clear this cell` is also a
    # clear, but its destination is the new CallStack row (not a register),
    # so it skips on ISBLANK of that dynamic cell via INDIRECT.
    assert_includes full_xml,
      %q{`parked_at_step` is already empty &#8212; continue to next step},
      "the ritual's parked_at_step clear should flip to a skip sentence"
    assert_match(
      %r{<cfRule type="expression"[^>]*><formula>ISBLANK\(INDIRECT\("CallStack!E"},
      cf_xml,
      "parked_at_step clear needs an ISBLANK(INDIRECT(CallStack!E...)) rule")

    # The ritual's `parked_at_step` / `return_into_reg` sets onto the active
    # ▶ row are also idempotent: skip when that stable cell already holds the
    # value (NOT(ISBLANK) guard + INDIRECT against the MAX(frame_id) row).
    assert_includes full_xml,
      %q{`parked_at_step` already holds },
      "the active-row parked_at_step set should flip to a skip sentence"
    assert_includes full_xml,
      %q{`return_into_reg` already holds },
      "the active-row return_into_reg set should flip to a skip sentence"
    assert_match(
      %r{<cfRule type="expression"[^>]*><formula>AND\(NOT\(ISBLANK\(INDIRECT\("CallStack!E" &amp; \(MATCH\(MAX\(CallStack_frame_id\)},
      cf_xml,
      "active-row parked_at_step set needs an AND(NOT(ISBLANK(INDIRECT(CallStack!E @ MAX frame_id))),…) rule")

    # ObjectHeap "In column A/B/C/D" sub-steps: the group's stable obj_id
    # and key come from the col-B line (heap_group_ctx). Xa flips the moment
    # its own column-A cell is the obj_id (last heap row, key still blank or
    # already this key) so it no longer waits for Xb, and stays purple once
    # the whole row exists. Xb/Xc/Xd stay content-addressed on
    # ObjectHeap_lookup_key (obj_id|key).
    assert_includes full_xml,
      %q{column A (obj_id) already set on this ObjectHeap row},
      "heap col A should flip as soon as column A holds the obj_id"
    assert_includes full_xml,
      %q{column B (key) already set on this ObjectHeap row},
      "heap col B should flip on row-exists"
    assert_includes full_xml,
      %q{column C (value) already holds },
      "heap col C should flip with the live value spliced in"
    # Xa: fresh-last-row OR the row already exists (revisit). The fresh
    # branch reads the last heap row's A/B via INDIRECT, not a position.
    assert_match(
      %r{<formula>OR\(AND\(LOWER\(INDIRECT\("ObjectHeap!A" &amp; \(COUNTA\(ObjectHeap_obj_id\)},
      full_xml,
      "heap col A needs the OR(AND(LOWER(INDIRECT(ObjectHeap!A last row))…),ISNUMBER(MATCH…)) rule")
    # Xb stays a plain content-addressed lookup-key existence check.
    assert_match(
      %r{<cfRule type="expression"[^>]*><formula>ISNUMBER\(MATCH\([^<]*ObjectHeap_lookup_key, 0\)\)</formula>},
      full_xml,
      "heap col B needs ISNUMBER(MATCH(obj|key, ObjectHeap_lookup_key, 0))")
    assert_match(
      %r{<formula>IFERROR\(LOWER\(INDEX\(ObjectHeap_value, MATCH\([^<]*ObjectHeap_lookup_key, 0\)\)&amp;""\)=LOWER\(},
      full_xml,
      "heap col C needs IFERROR(LOWER(INDEX(ObjectHeap_value, MATCH(...))&\"\")=LOWER(...))")

    # The SEND ritual's new-CallStack-row writes are intentionally NOT
    # idempotent now: frame_id / base_offset use a relative "row above"
    # anchor that is only correct in the destination CallStack row, so
    # there is no irep-sheet skip sentence/condition for them.
    refute_includes full_xml,
      %q{frame_id already set on the new CallStack row},
      "new-row frame_id must be non-idempotent (no skip sentence)"
    refute_includes full_xml,
      %q{base_offset already set on the new CallStack row},
      "new-row base_offset must be non-idempotent (no skip sentence)"
    assert_includes full_xml,
      %q{CallStack_next_frame_id},
      "new frame_id must source from the monotonic counter (CallStack_next_frame_id)"
    assert_includes full_xml,
      %q{INDEX(CallStack_base, MATCH(MAX(CallStack_ready_fid), CallStack_frame_id, 0))},
      "new base_offset must anchor on the deepest ready frame"
  end

  def test_enter_argc_placeholder_resolves_in_no_raw_ops_mode
    output, status = Open3.capture2e("ruby", BIN, "compile", DEMO, "-o", @out_path, "--no-raw-ops")
    assert status.success?, "CLI failed: #{output}"

    full_xml, status = Open3.capture2("unzip", "-p", @out_path)
    assert status.success?

    refute_includes full_xml, "{{ARGC_COL}}"
    assert_match(%r{LARGE\(CallStack_ready_fid, 2\)[^<]+?'!F"}, full_xml,
      "ENTER's argc lookup should reference column F when --no-raw-ops shifts argc one column left")
  end

  # The irep REGISTERS table carries its own IN SYNC panel — the same
  # affordance as VMStack's, but validating Editable against the
  # VMStack-backed Initial column instead of Returning. VMStack's panel sums
  # the named range (SUM(VMStack_dirty)); the irep one sums a direct
  # per-sheet dirty range (SUM($G$..) in raw-ops, $F$ in no-raw-ops), so the
  # SUM($<col>$ shape is unique to the register panel.
  def test_irep_registers_have_in_sync_panel
    output, status = Open3.capture2e("ruby", BIN, "compile", DEMO, "-o", @out_path)
    assert status.success?, "CLI failed compiling talk_demo.rb: #{output}"

    full_xml, status = Open3.capture2("unzip", "-p", @out_path)
    assert status.success?

    assert_match(%r{IF\(SUM\(\$G\$\d+:\$G\$\d+\)=0, "[^"]*IN SYNC"},
      full_xml,
      "irep registers should have an IN SYNC panel summing the hidden " \
      "dirty column G (default raw-ops mode)")
    assert_match(%r{<f>IF\(C\d+=D\d+, 0, 1\)</f>}, full_xml,
      "irep registers need per-row Initial-vs-Editable dirty markers")
    assert_match(%r{<conditionalFormatting sqref="E\d+">}, full_xml,
      "the register sync panel needs green/red conditional formatting")
  end

  def test_irep_registers_in_sync_panel_in_no_raw_ops_mode
    output, status = Open3.capture2e("ruby", BIN, "compile", DEMO, "-o", @out_path, "--no-raw-ops")
    assert status.success?, "CLI failed: #{output}"

    full_xml, status = Open3.capture2("unzip", "-p", @out_path)
    assert status.success?

    assert_match(%r{IF\(SUM\(\$F\$\d+:\$F\$\d+\)=0, "[^"]*IN SYNC"},
      full_xml,
      "with --no-raw-ops the register dirty column shifts to the hidden " \
      "column F, so the panel must sum $F$ instead of $G$")
  end

  def test_irep_names_are_globally_unique_in_registry
    # Multiple child lambdas at index 0 of their respective parents
    # would all be named "lambda_0" without disambiguation, colliding
    # in the Registry. VLOOKUP("lambda_0", Registry_IREPs, ...) would
    # then return the first-registered sheet and SEND :call would
    # dispatch to the wrong body — making nested closures (like
    # closure_counter / test_closure_env) impossible to step through.
    src = File.join(@tmp_dir, "nested_lambdas.rb")
    out = File.join(@tmp_dir, "nested_lambdas.xlsx")
    File.write(src, <<~RUBY)
      make = -> {
        x = 42
        -> { x }
      }
      puts make.call.call
    RUBY
    begin
      output, status = Open3.capture2e("ruby", BIN, "compile", src, "-o", out)
      assert status.success?, output

      script = File.join(@tmp_dir, "check_unique_ireps.py")
      File.write(script, <<~PY)
        from openpyxl import load_workbook
        wb = load_workbook(#{out.inspect}, data_only=False)
        reg = wb["_Registry"]
        names = []
        for r in range(1, reg.max_row + 1):
            name = reg.cell(row=r, column=1).value
            sheet = reg.cell(row=r, column=2).value
            if name and sheet and isinstance(sheet, str) and sheet.startswith("irep_"):
                names.append(name)
        dups = [n for n in set(names) if names.count(n) > 1]
        assert not dups, f"Registry has duplicate irep names: {dups} (all: {names})"
        # Specifically check the nested-lambda case: outer and inner both
        # at idx 0 of their parents.
        assert "lambda_0" in names, "expected outer lambda named lambda_0"
        assert "lambda_0__2" in names, "expected inner lambda named lambda_0__2 (disambiguated)"
        print("OK", names)
      PY
      out_check, st = Open3.capture2e("python3", script)
      unless st.success?
        out_check, st = Open3.capture2e("nix-shell", "-p", "python3Packages.openpyxl",
                                         "--run", "python3 #{script}")
      end
      assert st.success?, "registry check failed: #{out_check}"
    ensure
      FileUtils.rm_f(src)
      FileUtils.rm_f(out)
      FileUtils.rm_f(File.join(@tmp_dir, "check_unique_ireps.py"))
    end
  end

  def test_new_frame_nav_does_not_target_callers_row
    # SEND ritual's new-row sub-step navs (parked, proc_id, return_into)
    # must target the new row, NOT the caller's row, even before the user
    # has typed irep on the new row. Previously the row-expr was
    # COUNTA(irep)+first-1, which resolved to the *caller's* row when
    # irep was absent — silently typing the new-frame data on top of the
    # caller and never creating the new frame.
    src = File.join(@tmp_dir, "nav_new_row.rb")
    out = File.join(@tmp_dir, "nav_new_row.xlsx")
    File.write(src, "def f; end\nf\n")
    begin
      output, status = Open3.capture2e("ruby", BIN, "compile", src, "-o", out)
      assert status.success?, output

      script = File.join(@tmp_dir, "check_nav_new_row.py")
      File.write(script, <<~PY)
        from openpyxl import load_workbook
        wb = load_workbook(#{out.inspect}, data_only=False)
        bad = "COUNTA(CallStack_irep) + CallStack_first_data_row - 1"
        good = "MATCH(CallStack_next_frame_id, CallStack_frame_id, 0)"
        # `def f; end; f` is a plain method call — its proc_id step is inert
        # (no link), so probe return_into instead. Same MATCH-anchored row
        # expression underlies every new-row nav.
        found = False
        for sheet in wb.sheetnames:
            if not sheet.startswith("irep_"): continue
            ws = wb[sheet]
            for row in ws.iter_rows(values_only=True):
                for v in row:
                    if isinstance(v, str) and "→ new row, return_to" in v:
                        found = True
                        assert bad not in v, "still using buggy caller-targeting formula"
                        assert good in v, "expected MATCH-anchored row expr, got: " + v[:200]
        assert found, "no '→ new row, return_to' link found in any irep_* sheet"
        print("OK")
      PY
      check_out, st = Open3.capture2e("python3", script)
      unless st.success?
        check_out, st = Open3.capture2e("nix-shell", "-p", "python3Packages.openpyxl", "--run", "python3 #{script}")
      end
      assert st.success?, "check failed: #{check_out}"
    ensure
      FileUtils.rm_f(src)
      FileUtils.rm_f(out)
      FileUtils.rm_f(File.join(@tmp_dir, "check_nav_new_row.py"))
    end
  end

  def test_heavy_return_snapshot_check_row_tinted_nav_purple
    # The heavy-RETURN check step ("N Proc(s) captured this frame —
    # snapshot below" / "No Proc captured — skip the next sub-step rows")
    # is a decide/skip step, not a value write. It must use OP_NAV_FILL
    # (#E2DAF0 purple), not the default OP_WRITE_FILL (blue).
    src = File.join(@tmp_dir, "snapshot_color.rb")
    out = File.join(@tmp_dir, "snapshot_color.xlsx")
    File.write(src, <<~RUBY)
      make = -> {
        x = 42
        -> { x }
      }
      f = make.call
      puts f.call
    RUBY
    begin
      output, status = Open3.capture2e("ruby", BIN, "compile", src, "-o", out)
      assert status.success?, "CLI failed: #{output}"

      check_script = File.join(@tmp_dir, "check_snapshot_color.py")
      File.write(check_script, <<~PY)
        from openpyxl import load_workbook
        wb = load_workbook(#{out.inspect})
        # The outer lambda's body is the irep that contains the inner LAMBDA,
        # so its RETURN gets the heavy snapshot path.
        found = None
        for sheet in wb.sheetnames:
            if not sheet.startswith("irep_"):
                continue
            ws = wb[sheet]
            for r in range(1, ws.max_row + 1):
                for c in range(1, ws.max_column + 1):
                    v = ws.cell(row=r, column=c).value
                    if isinstance(v, str) and "captured this frame" in v:
                        # Body column is column 4 in this layout.
                        fill = ws.cell(row=r, column=4).fill.fgColor.rgb
                        found = (sheet, r, fill)
                        break
                if found:
                    break
            if found:
                break
        assert found, "snapshot check row not found in any irep_* sheet"
        sheet, r, fill = found
        assert fill and fill.upper().endswith("E2DAF0"), \\
            f"snapshot check at {sheet}!body row {r} has fill {fill!r}, expected E2DAF0 (NAV purple)"
        print("OK", sheet, r, fill)
      PY
      out_check, st = Open3.capture2e("python3", check_script)
      unless st.success?
        out_check, st = Open3.capture2e(
          "nix-shell", "-p", "python3Packages.openpyxl",
          "--run", "python3 #{check_script}"
        )
      end
      assert st.success?, "snapshot-color check failed: #{out_check}"
    ensure
      FileUtils.rm_f(src)
      FileUtils.rm_f(out)
      FileUtils.rm_f(File.join(@tmp_dir, "check_snapshot_color.py"))
    end
  end

  def test_recursion_prep_sheet_and_ready_gated_nav
    src = File.join(@tmp_dir, "rec_e2e.rb")
    out = File.join(@tmp_dir, "rec_e2e.xlsx")
    File.write(src, <<~RUBY)
      def factorial(n)
        if n <= 1
          1
        else
          n * factorial(n - 1)
        end
      end
      puts factorial(5)
    RUBY
    begin
      output, status = Open3.capture2e("ruby", BIN, "compile", src, "-o", out)
      assert status.success?, "CLI failed compiling recursive program: #{output}"

      workbook_xml, status = Open3.capture2("unzip", "-p", out, "xl/workbook.xml")
      assert status.success?
      full_xml, status = Open3.capture2("unzip", "-p", out)
      assert status.success?

      # Part A: irep registers anchor on the active frame, not first match.
      assert_includes full_xml,
        "INDEX(CallStack_base, IF(INDEX(CallStack_irep, MATCH(MAX(CallStack_frame_id), CallStack_frame_id, 0))=",
        "recursive irep registers must anchor on the active frame"

      # _prep sheet exists.
      assert_includes workbook_xml, %(name="_prep"), "workbook missing _prep sheet"

      # Per-frame ready bit + prep nav targets are defined.
      %w[CallStack_ready Nav_prep_landing Nav_prep_notes Nav_prep_ready].each do |name|
        assert_match(/<definedName[^>]*name="#{Regexp.escape(name)}"/, workbook_xml,
                     "workbook missing defined name #{name}")
      end

      # CallStack carries a `ready` column.
      assert_includes full_xml, "<t>ready</t>", "CallStack must have a ready column"

      # Back-link is ready-gated: not ready → _prep, else the frame.
      nav_back = workbook_xml[/<definedName[^>]*name="Nav_back_active_frame"[^>]*>(.*?)<\/definedName>/m, 1]
      refute_nil nav_back
      assert_includes nav_back, "INDEX(CallStack_ready,",
        "back-link must read the active frame's ready bit"
      assert_includes nav_back, "Nav_prep_landing",
        "back-link must route a not-ready frame to the prep sheet"

      # Per-CallStack-row resume links are ready-gated too.
      row_nav = workbook_xml.scan(/<definedName[^>]*name="Nav_callstack_row\d+"[^>]*>(.*?)<\/definedName>/m).flatten
      refute_empty row_nav
      assert(row_nav.all? { |v| v.include?("Nav_prep_landing") },
        "every per-row resume link must route a not-ready frame to prep")

      # Deleting the ▶ row must also clear `ready` and `proc_id` (B:H = 7-wide
      # selection), so a reused stack slot can't look pre-prepped or carry a
      # stale proc reference.
      adc = workbook_xml[/<definedName[^>]*name="CallStack_active_data_cells"[^>]*>(.*?)<\/definedName>/m, 1]
      refute_nil adc
      assert_includes adc, "0, 1, 7)", "active-row selection must span B:H (include ready and proc_id)"
    ensure
      FileUtils.rm_f(src)
      FileUtils.rm_f(out)
    end
  end

  def test_send_proc_id_leave_blank_step_has_skip_color_and_conditional_link
    # `proc_id (leave blank — no Proc obj_id for method calls):` is an
    # inert verification step for plain method calls. Requirements:
    #   * Value cell holds the standard "x" marker (so the user and the
    #     executor have something to stamp into Notes — empty value cells
    #     made the row unwalkable for humans and hid bugs from the
    #     executor's value→Notes stamping).
    #   * Base fill = OP_NAV_FILL (purple #E2DAF0, the "skip" color) on
    #     body/value/notes — not grey, which doesn't convey skip-able.
    #   * A CF rule that flips the row to OP_DELETE_FILL (red #F0B8B0)
    #     when the target cell (CallStack column F of the new row) is
    #     non-empty — i.e. the user accidentally set it and needs to
    #     delete it. Without this the user gets no signal that they
    #     made a mistake.
    #   * The navigation link is gated: blank when target is empty
    #     (nothing to navigate to), wired up when target is non-empty
    #     (so the user can jump there to clean up). With no link in the
    #     steady state, the "x" marker can't lead the user astray.
    src = File.join(@tmp_dir, "proc_id_inert.rb")
    out = File.join(@tmp_dir, "proc_id_inert.xlsx")
    File.write(src, "def f; end\nf\n")
    begin
      output, status = Open3.capture2e("ruby", BIN, "compile", src, "-o", out)
      assert status.success?, output

      script = File.join(@tmp_dir, "check_proc_id_inert.py")
      File.write(script, <<~PY)
        from openpyxl import load_workbook
        from openpyxl.utils import get_column_letter

        wb = load_workbook(#{out.inspect}, data_only=False)
        target_phrase = "proc_id (leave blank"
        SKIP_FILL = "E2DAF0"     # OP_NAV_FILL
        DELETE_FILL = "F0B8B0"   # OP_DELETE_FILL

        def fill_rgb(cell):
            f = cell.fill
            if not f or f.fill_type != "solid":
                return None
            rgb = f.start_color.rgb
            return rgb.upper() if isinstance(rgb, str) else None

        def cf_for_row(ws, r):
            hits = []
            for cf_range, rules in ws.conditional_formatting._cf_rules.items():
                refs = str(cf_range.sqref if hasattr(cf_range, "sqref") else cf_range)
                if f"A{r}:" not in refs and f":{get_column_letter(6)}{r}" not in refs:
                    continue
                for rule in rules:
                    fill = rule.dxf.fill if rule.dxf and rule.dxf.fill else None
                    color = fill.bgColor.rgb if fill else None
                    if isinstance(color, str):
                        color = color.upper()
                    hits.append((rule.formula, color))
            return hits

        hits = []
        for name in wb.sheetnames:
            if not name.startswith("irep_"):
                continue
            ws = wb[name]
            for r in range(1, ws.max_row + 1):
                desc = ws.cell(row=r, column=4).value
                if not isinstance(desc, str) or target_phrase not in desc:
                    continue
                body_cell = ws.cell(row=r, column=4)
                value_cell = ws.cell(row=r, column=5)
                link_cell = ws.cell(row=r, column=9)
                hits.append({
                    "name": name, "r": r, "desc": desc,
                    "val": value_cell.value, "link": link_cell.value,
                    "body_fill": fill_rgb(body_cell),
                    "value_fill": fill_rgb(value_cell),
                    "cf": cf_for_row(ws, r),
                })
        assert hits, "no 'proc_id (leave blank' step found in any irep sheet"
        for h in hits:
            ctx = f"{h['name']}!row{h['r']}"

            # The standard "x" marker — same as every other purple/SKIP
            # row, so humans have something to paste into Notes and the
            # executor's value→Notes stamping doesn't have to fall back.
            # Safe because the link is gated below (no link in the steady
            # state → no place for "x" to be misdirected to).
            assert h["val"] == "x", (
                f"{ctx}: inert step must display the standard 'x' marker, "
                f"got {h['val']!r}"
            )

            # Base fill: purple skip on body + value.
            for slot in ("body_fill", "value_fill"):
                got = h[slot]
                assert got and got.endswith(SKIP_FILL), (
                    f"{ctx}: {slot} must be the skip color ({SKIP_FILL}), "
                    f"got {got!r} — purple signals 'you can skip; the cell is "
                    f"already blank as required'"
                )

            # CF rule must turn the row red when the target cell is non-empty.
            cf_hits = h["cf"]
            assert cf_hits, f"{ctx}: missing CF rule for inert step"
            red_rules = [
                (formula, color) for formula, color in cf_hits
                if color and color.endswith(DELETE_FILL)
            ]
            assert red_rules, (
                f"{ctx}: no CF rule flips fill to OP_DELETE_FILL ({DELETE_FILL}) — "
                f"got rules {cf_hits!r}. Without this, the user gets no signal "
                f"when they mistakenly set the proc_id."
            )
            formulas_text = " ".join(str(f) for f, _ in red_rules)
            assert '<>""' in formulas_text and "INDIRECT(\\"CallStack!F\\"" in formulas_text, (
                f"{ctx}: red CF rule must test that CallStack!F (the new row's "
                f"proc_id column) is non-empty, got {formulas_text!r}"
            )

            # Link is wrapped in IF() so it stays blank by default and only
            # surfaces when the CF goes red.
            link = h["link"]
            assert isinstance(link, str) and link.startswith("=IF("), (
                f"{ctx}: inert link must be wrapped in =IF(target<>\\"\\", ...), "
                f"got {link!r}"
            )
            assert "HYPERLINK" in link and "→ new row, proc_id" in link, (
                f"{ctx}: inert link must still produce the proc_id navigation "
                f"when the CF condition fires"
            )

        print("OK", len(hits), "inert step(s) verified")
      PY
      check_out, st = Open3.capture2e("python3", script)
      unless st.success?
        check_out, st = Open3.capture2e("nix-shell", "-p", "python3Packages.openpyxl",
                                         "--run", "python3 #{script}")
      end
      assert st.success?, "inert-step check failed: #{check_out}"
    ensure
      FileUtils.rm_f(src)
      FileUtils.rm_f(out)
      FileUtils.rm_f(File.join(@tmp_dir, "check_proc_id_inert.py"))
    end
  end

  def test_gets_emits_exit_code_pause_and_index_formula
    # `gets` is a *pause*: step 1 has the human paste the `stdin` sentinel
    # into Exit_code (the watcher treats it as a pause signal); step 2 is
    # a plain Set R[a] reading the just-written Stdin row via INDEX/COUNTA.
    # The workbook must carry the Stdin scaffolding (named range,
    # first-row anchor, visible section header) plus the literal `stdin`
    # token in step 1's value cell so the human knows what to paste.
    src = File.join(@tmp_dir, "gets_basic.rb")
    out = File.join(@tmp_dir, "gets_basic.xlsx")
    File.write(src, "x = gets\nputs x\n")
    begin
      output, status = Open3.capture2e("ruby", BIN, "compile", src, "-o", out)
      assert status.success?, "CLI failed compiling gets: #{output}"

      workbook_xml, status = Open3.capture2("unzip", "-p", out, "xl/workbook.xml")
      assert status.success?

      %w[Stdin_data Stdin_first_data_row Exit_code].each do |name|
        assert_match(/<definedName[^>]*name="#{Regexp.escape(name)}"/, workbook_xml,
                     "workbook missing defined name #{name}")
      end

      full_xml, status = Open3.capture2("unzip", "-p", out)
      assert status.success?

      assert_includes full_xml,
        "Pause for stdin",
        "gets step 1 description must signal a pause-for-stdin"
      assert_includes full_xml,
        "save and CLOSE",
        "gets step 1 must instruct the human to save AND close the workbook " \
        "(Excel on macOS won't show the CLI's stdin write until reopen)"
      assert_includes full_xml,
        'IF(COUNTA(Stdin_data)=0, "", INDEX(Stdin_data, COUNTA(Stdin_data)))',
        "gets step 2 should read INDEX(Stdin_data, COUNTA(Stdin_data)) with a COUNTA=0 empty-guard"
      assert_includes full_xml,
        "Stdin (each line consumed by `gets`)",
        "stdin sheet should label the stdin section"

      # Step 1's link must be Exit_code — the watcher's pause sentinel
      # lives there, not in any new dedicated cell. The arrow is HTML-encoded
      # in the XML (`&#8594;`), so match the unencoded label text instead.
      assert_includes full_xml,
        "exit-code cell",
        "gets step 1 link must point at the Exit_code cell"
      assert_includes full_xml,
        '"#Exit_code"',
        "gets step 1's link HYPERLINK should target the Exit_code named cell"
    ensure
      FileUtils.rm_f(src)
      FileUtils.rm_f(out)
    end
  end

  def test_back_link_routes_to_done_with_dynamic_pause_content
    # When the human pastes `stdin` into Exit_code, the back-button must
    # NOT route to the next step (whose value cell is empty until the
    # CLI writes stdin). It routes to the Done sheet, which renders
    # paused/done/in-between content via formulas reading Exit_code and
    # CallStack_irep. No separate Paused sheet — one landing page,
    # three states.
    src = File.join(@tmp_dir, "gets_pause_routing.rb")
    out = File.join(@tmp_dir, "gets_pause_routing.xlsx")
    File.write(src, "puts gets\n")
    begin
      output, status = Open3.capture2e("ruby", BIN, "compile", src, "-o", out)
      assert status.success?, "CLI failed: #{output}"

      workbook_xml, status = Open3.capture2("unzip", "-p", out, "xl/workbook.xml")
      assert status.success?

      refute_match(/<sheet[^>]*name="Paused"/, workbook_xml,
                   "the Paused sheet was merged into Done — there should be no separate Paused tab")
      assert_match(/<definedName[^>]*name="Nav_paused"[^>]*>'Done'!\$A\$1/,
                   workbook_xml,
                   "Nav_paused must alias to Done (the merged landing page)")

      full_xml, status = Open3.capture2("unzip", "-p", out)
      assert status.success?

      # Back-button must short-circuit on Exit_code = "stdin" — the
      # pause sentinel — before falling through to the CallStack-empty
      # and active-frame branches. Without this the user walks past the
      # pause into an empty Set R[a] step.
      assert_includes full_xml, 'IF(Exit_code="stdin"',
        "back-button must short-circuit on Exit_code = stdin"
      assert_includes full_xml, "Nav_paused",
        "back-button must reference Nav_paused when Exit_code = stdin"
      assert_includes full_xml, "Save &amp; close",
        "the pause-state back-button label should tell the human to save & close"

      # The Done sheet's title and body must be formulas that flip
      # between paused/done/in-between content. The Continue link only
      # appears in the in-between state (Exit_code cleared + CallStack
      # non-empty) so the human has somewhere to go after the CLI writes
      # stdin and reopens the workbook on Done.
      assert_includes full_xml, "Paused for stdin",
        "Done sheet's title formula must include the paused-state label"
      assert_includes full_xml, "You're done",
        "Done sheet's title formula must include the done-state label"
      assert_includes full_xml, "Continue program",
        "Done sheet's title formula must include the in-between label"
      assert_includes full_xml, "The CLI on your terminal is waiting",
        "Done sheet's body must explain the pause to the human"
      assert_includes full_xml, "Continue to the next step",
        "Done sheet must carry a Continue link for the in-between state"
      assert_includes full_xml,
        'IF(AND(Exit_code&lt;&gt;"stdin", COUNTA(CallStack_irep)&gt;0)',
        "Continue link must gate on the in-between predicate"
    ensure
      FileUtils.rm_f(src)
      FileUtils.rm_f(out)
    end
  end

  def test_done_sheet_static_when_program_does_not_use_gets
    # Programs that never call gets get a flat static Done sheet — no
    # formula machinery, no Continue link, just the celebratory message.
    # Keeps the deliverable simple for the common case.
    output, status = Open3.capture2e("ruby", BIN, "compile", DEMO, "-o", @out_path)
    assert status.success?, "CLI failed: #{output}"

    workbook_xml, status = Open3.capture2("unzip", "-p", @out_path, "xl/workbook.xml")
    assert status.success?

    refute_match(/<sheet[^>]*name="Paused"/, workbook_xml,
                 "Paused sheet was removed — Done now handles both")
    assert_match(/<definedName[^>]*name="Nav_paused"[^>]*>'Done'!\$A\$1/,
                 workbook_xml,
                 "Nav_paused must alias to Done so the formula branch stays valid")

    full_xml, status = Open3.capture2("unzip", "-p", @out_path)
    assert status.success?

    # No dynamic title formula in the non-gets case — the title is the
    # static "🎉 You're done!" string, not an =IF(...).
    refute_includes full_xml, "Paused for stdin",
      "non-stdin programs shouldn't carry the paused-state label on Done"
    refute_includes full_xml, "Continue to the next step",
      "non-stdin programs shouldn't carry the Continue link"
  end

  def test_no_stdin_section_when_gets_not_called
    # If the program never calls `gets`, the stdout sheet must NOT carry
    # the stdin scaffolding — keeps the deliverable focused.
    output, status = Open3.capture2e("ruby", BIN, "compile", DEMO, "-o", @out_path)
    assert status.success?, "CLI failed: #{output}"

    workbook_xml, status = Open3.capture2("unzip", "-p", @out_path, "xl/workbook.xml")
    assert status.success?

    refute_match(/<definedName[^>]*name="Stdin_data"/, workbook_xml,
                 "talk_demo doesn't call gets — Stdin_data must not be defined")
    refute_match(/<definedName[^>]*name="Stdin_first_data_row"/, workbook_xml,
                 "talk_demo doesn't call gets — Stdin_first_data_row must not be defined")
  end

  def test_chomp_emits_trailing_newline_strip
    # `gets.chomp` is idiomatic; chomp must compile to a SET step whose
    # formula strips a trailing CHAR(10), not dispatch to a real method.
    src = File.join(@tmp_dir, "gets_chomp.rb")
    out = File.join(@tmp_dir, "gets_chomp.xlsx")
    File.write(src, "x = gets.chomp\nputs x\n")
    begin
      output, status = Open3.capture2e("ruby", BIN, "compile", src, "-o", out)
      assert status.success?, "CLI failed: #{output}"

      full_xml, status = Open3.capture2("unzip", "-p", out)
      assert status.success?

      assert_includes full_xml,
        "RIGHT(Editable_R",
        "chomp formula should test the last char with RIGHT(...)"
      assert_includes full_xml,
        "CHAR(10)",
        "chomp formula should compare against CHAR(10)"
    ensure
      FileUtils.rm_f(src)
      FileUtils.rm_f(out)
    end
  end

  def test_send_proc_id_block_dispatch_keeps_value_and_link
    # Contrast case: a block-dispatch SEND (BLKCALL) renders the proc_id
    # step with the receiver as the Proc — there IS a value to type and
    # a link to navigate. The inert detection must NOT misfire on the
    # `:call` variant whose description mentions "leave blank if it's a
    # regular object" mid-sentence.
    src = File.join(@tmp_dir, "proc_id_block.rb")
    out = File.join(@tmp_dir, "proc_id_block.xlsx")
    File.write(src, "p = -> { 1 }\np.call\n")
    begin
      output, status = Open3.capture2e("ruby", BIN, "compile", src, "-o", out)
      assert status.success?, output

      script = File.join(@tmp_dir, "check_proc_id_block.py")
      File.write(script, <<~PY)
        from openpyxl import load_workbook
        wb = load_workbook(#{out.inspect}, data_only=False)
        target_phrase = "proc_id (the receiver"
        hits = []
        for name in wb.sheetnames:
            if not name.startswith("irep_"):
                continue
            ws = wb[name]
            for r in range(1, ws.max_row + 1):
                desc = ws.cell(row=r, column=4).value
                if not isinstance(desc, str) or target_phrase not in desc:
                    continue
                value_cell = ws.cell(row=r, column=5)
                link_cell = ws.cell(row=r, column=9)
                hits.append((name, r, desc, value_cell.value, link_cell.value))
        assert hits, "no 'proc_id (the receiver' step found — block dispatch ritual missing?"
        for name, r, desc, val, link in hits:
            assert isinstance(val, str) and "Editable_R" in val and val.startswith("="), (
                f"{name}!E{r}: block-dispatch proc_id must carry the receiver "
                f"formula (=...Editable_R<n>), got {val!r}"
            )
            assert link, (
                f"{name}!I{r}: block-dispatch proc_id must keep its navigation link, "
                f"got {link!r}"
            )
        print("OK", len(hits), "non-inert proc_id step(s) verified")
      PY
      check_out, st = Open3.capture2e("python3", script)
      unless st.success?
        check_out, st = Open3.capture2e("nix-shell", "-p", "python3Packages.openpyxl",
                                         "--run", "python3 #{script}")
      end
      assert st.success?, "non-inert proc_id check failed: #{check_out}"
    ensure
      FileUtils.rm_f(src)
      FileUtils.rm_f(out)
      FileUtils.rm_f(File.join(@tmp_dir, "check_proc_id_block.py"))
    end
  end
end
