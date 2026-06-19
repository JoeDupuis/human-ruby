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
    @tmp_dir = File.expand_path("../tmp/test_compiled_formulas_#{name}", __dir__)
    FileUtils.mkdir_p(@tmp_dir)
    @out_path = File.join(@tmp_dir, "talk_demo_e2e.xlsx")
  end

  def teardown
    FileUtils.rm_rf(@tmp_dir)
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
    full_xml = full_xml.scrub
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
    full_xml = full_xml.scrub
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
    full_xml = full_xml.scrub
    assert status.success?

    refute_includes full_xml, "{{ARGC_COL}}",
      "{{ARGC_COL}} placeholder must be substituted before save"
    # The ENTER argc lookup uses LARGE(CallStack_ready_fid, 2) to find the
    # caller (second-largest ready frame_id). Monotonic frame_ids broke the
    # old `MAX(frame_id)-1` arithmetic (active=7 doesn't imply caller=6).
    # After the caller_irep is interpolated, the column letter follows as
    # "'!<COL>". Default raw-ops mode → argc at col H (the dedicated Type
    # column pushed everything from Value onward one column right).
    # `[^<]` keeps the match within a single formula's text content
    # (cell formulas can't contain `<` — those start XML tags).
    assert_match(%r{LARGE\(CallStack_ready_fid, 2\)[^<]+?'!H"}, full_xml,
      "ENTER's argc lookup should reference column H in default raw-ops mode")
    refute_match(%r{LARGE\(CallStack_ready_fid, 2\)[^<]+?'!G"}, full_xml,
      "ENTER must not reference column G in default raw-ops mode (Notes lives there)")
  end

  def test_set_and_clear_steps_flip_to_purple_skip_when_already_correct
    output, status = Open3.capture2e("ruby", BIN, "compile", DEMO, "-o", @out_path)
    assert status.success?, "CLI failed compiling talk_demo.rb: #{output}"

    full_xml, status = Open3.capture2("unzip", "-p", @out_path)
    full_xml = full_xml.scrub
    assert status.success?

    # `Set Rn to:` steps become a conditional description that renders the
    # action OR a "continue to next step" sentence, guarded by NOT(ISBLANK)
    # so a blank register is never mistaken for an already-zero one.
    assert_includes full_xml, "IF(AND(NOT(ISBLANK(",
      "Set steps should be rewritten to the idempotent-skip =IF formula"
    # `Clear Rn.` steps flip on emptiness.
    assert_includes full_xml, "is already empty — continue to next step",
      "Clear steps should render the already-empty skip sentence"
    assert_includes full_xml, 'already holds " &amp; ',
      "Set skip sentence should splice the live value via concatenation"
    # The "already correct" test must be type-tolerant: a register holding
    # the boolean FALSE has to match a value cell rendering the text
    # "false" (and 5 vs "5"). Brittle `reg=val` would miss those, so pin
    # the LOWER(...&"")=LOWER(...&"") shape.
    assert_match(/LOWER\(\$[A-Z]+\$\d+&amp;""\)=LOWER\(\$[A-Z]+\$\d+&amp;""\)/, full_xml,
      "Set idempotence must compare values text-coerced (boolean/number duality)")

    # In the structured (typed-substep) path the idempotence condition lives
    # in the Type-column `=IF(<cond>, "• SKIP", <base glyph>)` formula; the
    # runtime row-color CF then keys on that resolved glyph ($E="• SKIP" in
    # raw-ops mode, where the Type column is E). So the ISBLANK/AND(NOT(ISBLANK
    # shapes now appear in the Type-column formulas (sheet body), and the
    # cfRule itself fires on the glyph.
    cf_xml, status = Open3.capture2("unzip", "-p", @out_path, "xl/worksheets/sheet3.xml")
    assert status.success?
    # Clear-Rn flip: Type col is =IF(ISBLANK($<cell>), "• SKIP", "✕ DEL").
    assert_match(/IF\(ISBLANK\(\$[A-Z]+\$?\d+\),\s*"• SKIP",\s*"✕ DEL"\)/, cf_xml,
      "Clear steps need a Type-col =IF(ISBLANK(reg), SKIP, DEL) flip on irep_main")
    # Set-Rn flip: Type col is =IF(AND(NOT(ISBLANK($<cell>)),LOWER(...)=LOWER(...)), "• SKIP", "✎ SET").
    assert_match(/IF\(AND\(NOT\(ISBLANK\(\$[A-Z]+\$?\d+\)\),LOWER/, cf_xml,
      "Set steps need a Type-col =IF(AND(NOT(ISBLANK(reg)),…), SKIP, SET) flip on irep_main")
    # The row-color CF keys on the resolved SKIP glyph in the Type column (E).
    assert_match(/<cfRule type="expression"[^>]*><formula>\$E\d+="• SKIP"/, cf_xml,
      "the idempotent-skip row tint must fire on the Type-column SKIP glyph")

    # The SEND/EXEC ritual's `parked_at_step: clear this cell` is also a
    # clear, but its destination is the new CallStack row (not a register),
    # so it skips on ISBLANK of that dynamic cell via INDIRECT — now carried
    # in the col-A flip.
    assert_includes full_xml,
      %q{`parked_at_step` is already empty — continue to next step},
      "the ritual's parked_at_step clear should flip to a skip sentence"
    assert_match(
      %r{IF\(ISBLANK\(INDIRECT\("CallStack!E"},
      cf_xml,
      "parked_at_step clear needs a col-A IF(ISBLANK(INDIRECT(CallStack!E...))) flip")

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
      %r{IF\(AND\(NOT\(ISBLANK\(INDIRECT\("CallStack!E" &amp; \(MATCH\(MAX\(CallStack_frame_id\)},
      cf_xml,
      "active-row parked_at_step set needs a col-A AND(NOT(ISBLANK(INDIRECT(CallStack!E @ MAX frame_id))),…) flip")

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
    # In the structured (typed-substep) path these conditions live in the
    # col-A `=IF(<cond>, "• SKIP", "✎ SET")` flip (stored as a `<f>` cell
    # formula); the row-color CF then keys on the resolved SKIP glyph. So the
    # heap-existence shapes below now appear in col-A `<f>IF(<cond>,…` cells.
    # Xa: fresh-last-row OR the row already exists (revisit). The fresh
    # branch reads the last heap row's A/B via INDIRECT, not a position.
    assert_match(
      %r{<f>IF\(OR\(AND\(LOWER\(INDIRECT\("ObjectHeap!A" &amp; \(COUNTA\(ObjectHeap_obj_id\)},
      full_xml,
      "heap col A needs the col-A IF(OR(AND(LOWER(INDIRECT(ObjectHeap!A last row))…),ISNUMBER(MATCH…)) flip")
    # Xb stays a plain content-addressed lookup-key existence check.
    assert_match(
      %r{<f>IF\(ISNUMBER\(MATCH\([^<]*ObjectHeap_lookup_key, 0\)\),},
      full_xml,
      "heap col B needs col-A IF(ISNUMBER(MATCH(obj|key, ObjectHeap_lookup_key, 0)),…)")
    assert_match(
      %r{<f>IF\(IFERROR\(LOWER\(INDEX\(ObjectHeap_value, MATCH\([^<]*ObjectHeap_lookup_key, 0\)\)&amp;""\)=LOWER\(},
      full_xml,
      "heap col C needs col-A IF(IFERROR(LOWER(INDEX(ObjectHeap_value, MATCH(...))&\"\")=LOWER(...)),…)")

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
    full_xml = full_xml.scrub
    assert status.success?

    refute_includes full_xml, "{{ARGC_COL}}"
    assert_match(%r{LARGE\(CallStack_ready_fid, 2\)[^<]+?'!G"}, full_xml,
      "ENTER's argc lookup should reference column G when --no-raw-ops puts argc there (Type column shifted everything one column right)")
  end

  # The irep REGISTERS table carries its own IN SYNC panel — the same
  # affordance as VMStack's, but validating Editable against the
  # VMStack-backed Initial column instead of Returning. VMStack's panel sums
  # the named range (SUM(VMStack_dirty)); the irep one sums a direct
  # per-sheet dirty range (SUM($H$..) in raw-ops, $G$ in no-raw-ops), so the
  # SUM($<col>$ shape is unique to the register panel.
  def test_irep_registers_have_in_sync_panel
    output, status = Open3.capture2e("ruby", BIN, "compile", DEMO, "-o", @out_path)
    assert status.success?, "CLI failed compiling talk_demo.rb: #{output}"

    full_xml, status = Open3.capture2("unzip", "-p", @out_path)
    full_xml = full_xml.scrub
    assert status.success?

    assert_match(%r{IF\(SUM\(\$H\$\d+:\$H\$\d+\)=0, "[^"]*IN SYNC"},
      full_xml,
      "irep registers should have an IN SYNC panel summing the hidden " \
      "dirty column H (default raw-ops mode; the Type column pushed the " \
      "hidden argc/dirty column from G to H)")
    assert_match(%r{<f>IF\(C\d+=D\d+, 0, 1\)</f>}, full_xml,
      "irep registers need per-row Initial-vs-Editable dirty markers")
    assert_match(%r{<conditionalFormatting sqref="E\d+">}, full_xml,
      "the register sync panel needs green/red conditional formatting")
  end

  def test_irep_registers_in_sync_panel_in_no_raw_ops_mode
    output, status = Open3.capture2e("ruby", BIN, "compile", DEMO, "-o", @out_path, "--no-raw-ops")
    assert status.success?, "CLI failed: #{output}"

    full_xml, status = Open3.capture2("unzip", "-p", @out_path)
    full_xml = full_xml.scrub
    assert status.success?

    assert_match(%r{IF\(SUM\(\$G\$\d+:\$G\$\d+\)=0, "[^"]*IN SYNC"},
      full_xml,
      "with --no-raw-ops the register dirty column shifts to the hidden " \
      "column G, so the panel must sum $G$ instead of $F$")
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
      full_xml = full_xml.scrub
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
            # raw-ops layout: Description=D(4), Type=E(5), Value=F(6),
            # Notes=G(7). The row-band flip CF spans "A{r} D{r}:G{r}", so it
            # ends at the Notes column (7).
            hits = []
            for cf_range, rules in ws.conditional_formatting._cf_rules.items():
                refs = str(cf_range.sqref if hasattr(cf_range, "sqref") else cf_range)
                if f"A{r} " not in refs and f":{get_column_letter(7)}{r}" not in refs:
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
                body_cell = ws.cell(row=r, column=4)   # Description (D)
                type_cell = ws.cell(row=r, column=5)   # Type glyph (E)
                value_cell = ws.cell(row=r, column=6)  # Value (F)
                link_cell = ws.cell(row=r, column=10)  # Links (J)
                hits.append({
                    "name": name, "r": r, "desc": desc,
                    "val": value_cell.value, "link": link_cell.value,
                    # The type glyph (and its =IF flip) now lives in the
                    # dedicated Type column, not column A. Keep the "col_a"
                    # key name for the assertions below.
                    "col_a": type_cell.value,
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
            # In the structured (typed-substep) path the condition lives in the
            # col-A `=IF(<target><>"", "✕ DEL", "• SKIP")` formula and the row's
            # color CF keys on that resolved glyph ($A="✕ DEL"). So assert BOTH:
            # a red CF rule gated on the DEL glyph, and the col-A formula
            # carrying the CallStack!F non-empty test that drives it.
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
            red_formulas_text = " ".join(str(f) for f, _ in red_rules)
            assert '"✕ DEL"' in red_formulas_text, (
                f"{ctx}: red CF rule must fire on the DEL glyph (Type col=\\"✕ DEL\\"), "
                f"got {red_formulas_text!r}"
            )
            col_a = str(h["col_a"] or "")
            assert '<>""' in col_a and 'INDIRECT("CallStack!F"' in col_a, (
                f"{ctx}: Type-column formula must test that CallStack!F (the new "
                f"row's proc_id column) is non-empty to drive the DEL flip, "
                f"got {col_a!r}"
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
      assert st.success?, "inert-step check failed: #{check_out}"
    ensure
      FileUtils.rm_f(src)
      FileUtils.rm_f(out)
      FileUtils.rm_f(File.join(@tmp_dir, "check_proc_id_inert.py"))
    end
  end

  def test_conditional_jump_continue_branch_is_purple_skip_with_no_link
    # A conditional jump (JMPIF/JMPNOT/JMPNIL) is dynamic: its fall-through
    # ("Continue to step N") is a SINGLE-step skip — the next step is the row
    # directly below, so it's purple with NO link. Its "Skip to step M"
    # branch is a MULTI-step skip — the user jumps forward over intervening
    # steps (whose notes must be settled), so it's a yellow jump WITH a link.
    # The row is therefore purple-by-default and CF-flips to yellow exactly
    # when the skip branch fires; the link is blank on the continue branch.
    src = File.join(@tmp_dir, "cond_jump.rb")
    out = File.join(@tmp_dir, "cond_jump.xlsx")
    # `if`/`else` -> JMPNOT, `while` -> JMPIF, `&.` -> JMPNIL: all three kinds.
    File.write(src, <<~RUBY)
      x = 5
      if x > 3
        puts "big"
      end
      i = 0
      while i < 3
        i = i + 1
      end
      y = x&.to_s
    RUBY
    output, status = Open3.capture2e("ruby", BIN, "compile", src, "-o", out)
    assert status.success?, "CLI failed compiling conditional-jump program: #{output}"

    script = File.join(@tmp_dir, "check_cond_jump.py")
    File.write(script, <<~PY)
      from openpyxl import load_workbook
      from openpyxl.utils import range_boundaries

      wb = load_workbook(#{out.inspect}, data_only=False)
      NAV = "E2DAF0"; JUMP = "FFEB9C"
      # raw-ops layout: Description=D(4), Type=E(5), Value=F(6), Notes=G(7),
      # Links=J(10). The Type column shifted Value/Links one column right.
      BODY_COL, VALUE_COL, LINK_COL = 4, 6, 10

      def fill_rgb(cell):
          f = cell.fill
          if not f or f.fill_type != "solid":
              return None
          rgb = f.start_color.rgb
          return rgb.upper() if isinstance(rgb, str) else None

      def cf_fills_for_cell(ws, col, r):
          out = []
          for cf_range, rules in ws.conditional_formatting._cf_rules.items():
              sqref = str(cf_range.sqref if hasattr(cf_range, "sqref") else cf_range)
              covered = False
              for part in sqref.split():
                  try:
                      mnc, mnr, mxc, mxr = range_boundaries(part)
                  except Exception:
                      continue
                  if mnc <= col <= (mxc or mnc) and mnr <= r <= (mxr or mnr):
                      covered = True
                      break
              if not covered:
                  continue
              for rule in rules:
                  fill = rule.dxf.fill if rule.dxf and rule.dxf.fill else None
                  color = fill.bgColor.rgb if fill and fill.bgColor else None
                  if isinstance(color, str):
                      color = color.upper()
                  out.append(color)
          return out

      def ends(c, suf):
          return bool(c) and c.endswith(suf)

      hits = []
      for name in wb.sheetnames:
          if not name.startswith("irep_"):
              continue
          ws = wb[name]
          for r in range(1, ws.max_row + 1):
              desc = ws.cell(row=r, column=BODY_COL).value
              # A conditional-jump desc carries BOTH branch sentences and reads
              # the register (Editable_R...), distinguishing it from the frame
              # -entry resume row (which reads CallStack_parked_at).
              if not isinstance(desc, str):
                  continue
              if "Continue to step" not in desc or "Skip to step" not in desc:
                  continue
              if "Editable_R" not in desc:
                  continue
              hits.append({
                  "ctx": f"{name}!row{r}",
                  "desc": desc,
                  "body_fill": fill_rgb(ws.cell(row=r, column=BODY_COL)),
                  "link": ws.cell(row=r, column=LINK_COL).value,
                  "link_cf": cf_fills_for_cell(ws, LINK_COL, r),
                  "body_cf": cf_fills_for_cell(ws, BODY_COL, r),
              })

      assert hits, "no conditional-jump (JMPIF/JMPNOT/JMPNIL) row found"
      for h in hits:
          ctx = h["ctx"]
          # Purple by default (single-step continue is the steady presentation).
          assert ends(h["body_fill"], NAV), (
              f"{ctx}: conditional-jump body must be purple ({NAV}) by default, "
              f"got {h['body_fill']!r} — desc {h['desc']!r}"
          )
          link = h["link"]
          assert isinstance(link, str) and link.startswith("=IF("), (
              f"{ctx}: jump link must be an =IF(...) gated formula, got {link!r}"
          )
          # Exactly one HYPERLINK (the multi-step skip branch); the
          # single-step continue branch is empty and the "(continue)" link is
          # gone.
          assert link.count("HYPERLINK(") == 1, (
              f"{ctx}: only the skip branch links — found "
              f"{link.count('HYPERLINK(')} HYPERLINKs in {link!r}"
          )
          assert "(continue)" not in link, (
              f"{ctx}: the single-step 'Continue to step N' branch must not "
              f"link, got {link!r}"
          )
          # Both the row and the link cell flip to yellow (OP_JUMP_FILL) when
          # the multi-step skip branch is taken.
          assert any(ends(c, JUMP) for c in h["body_cf"]), (
              f"{ctx}: body needs a CF rule flipping to yellow ({JUMP}) on the "
              f"skip branch, got {h['body_cf']!r}"
          )
          assert any(ends(c, JUMP) for c in h["link_cf"]), (
              f"{ctx}: link cell needs a CF rule flipping to yellow ({JUMP}) on "
              f"the skip branch, got {h['link_cf']!r}"
          )

      print("OK", len(hits), "conditional-jump row(s) verified")
    PY
    check_out, st = Open3.capture2e("python3", script)
    assert st.success?, "conditional-jump check failed: #{check_out}"
  ensure
    FileUtils.rm_f(File.join(@tmp_dir, "check_cond_jump.py"))
  end

  def test_frame_entry_resume_step_has_no_link_when_purple
    # The (frame entry) "resume?" sub-row is purple-by-default ("Continue
    # to step 1") and CF-flips to yellow ("Skip to step N") only when this
    # sheet IS the active frame AND that frame parked here. Per the substep
    # taxonomy a PURPLE skip NEVER carries a link — so in the default
    # (continue) state the link cell must be empty, with the HYPERLINK
    # surfacing only on the yellow (parked) branch. Regression guard: the
    # row used to emit a yellow link to step 1 even while purple.
    output, status = Open3.capture2e("ruby", BIN, "compile", DEMO, "-o", @out_path)
    assert status.success?, "CLI failed compiling talk_demo.rb: #{output}"

    script = File.join(@tmp_dir, "check_resume_link.py")
    File.write(script, <<~PY)
      from openpyxl import load_workbook
      from openpyxl.utils import range_boundaries

      wb = load_workbook(#{@out_path.inspect}, data_only=False)
      NAV = "E2DAF0"    # OP_NAV_FILL  (purple skip)
      JUMP = "FFEB9C"   # OP_JUMP_FILL (yellow jump)
      # raw-ops layout: Description=D(4), Type=E(5), Value=F(6), Notes=G(7),
      # Links=J(10). The Type column shifted Value/Links one column right.
      BODY_COL, VALUE_COL, LINK_COL = 4, 6, 10

      def fill_rgb(cell):
          f = cell.fill
          if not f or f.fill_type != "solid":
              return None
          rgb = f.start_color.rgb
          return rgb.upper() if isinstance(rgb, str) else None

      def cf_fills_for_cell(ws, col, r):
          out = []
          for cf_range, rules in ws.conditional_formatting._cf_rules.items():
              sqref = str(cf_range.sqref if hasattr(cf_range, "sqref") else cf_range)
              covered = False
              for part in sqref.split():
                  try:
                      mnc, mnr, mxc, mxr = range_boundaries(part)
                  except Exception:
                      continue
                  if mnc <= col <= (mxc or mnc) and mnr <= r <= (mxr or mnr):
                      covered = True
                      break
              if not covered:
                  continue
              for rule in rules:
                  fill = rule.dxf.fill if rule.dxf and rule.dxf.fill else None
                  color = fill.bgColor.rgb if fill and fill.bgColor else None
                  if isinstance(color, str):
                      color = color.upper()
                  out.append((str(rule.formula), color))
          return out

      hits = []
      for name in wb.sheetnames:
          if not name.startswith("irep_"):
              continue
          ws = wb[name]
          for r in range(1, ws.max_row + 1):
              desc = ws.cell(row=r, column=BODY_COL).value
              # The frame-entry resume desc is the only "Continue to step 1"
              # row that reads the parked register (JMP fall-through rows read
              # Editable_R, not CallStack_parked_at).
              if not isinstance(desc, str):
                  continue
              if "Continue to step 1" not in desc or "CallStack_parked_at" not in desc:
                  continue
              hits.append({
                  "ctx": f"{name}!row{r}",
                  "body_fill": fill_rgb(ws.cell(row=r, column=BODY_COL)),
                  "link": ws.cell(row=r, column=LINK_COL).value,
                  "link_fill": fill_rgb(ws.cell(row=r, column=LINK_COL)),
                  "link_cf": cf_fills_for_cell(ws, LINK_COL, r),
              })

      assert hits, "no (frame entry) resume sub-row found in any irep sheet"
      for h in hits:
          ctx = h["ctx"]

          # The default (steady) state is purple.
          assert h["body_fill"] and h["body_fill"].endswith(NAV), (
              f"{ctx}: resume body must be purple ({NAV}) by default, got {h['body_fill']!r}"
          )

          link = h["link"]
          assert isinstance(link, str) and link.startswith("=IF("), (
              f"{ctx}: resume link must be an =IF(...) gated formula, got {link!r}"
          )
          # Purple (continue) branch carries NO link — only the yellow
          # (parked) branch links. So exactly one HYPERLINK, and the
          # "(continue)" link is gone entirely.
          assert link.count("HYPERLINK(") == 1, (
              f"{ctx}: purple resume row must emit a link only on the parked "
              f"(yellow) branch — found {link.count('HYPERLINK(')} HYPERLINKs in {link!r}"
          )
          assert "(continue)" not in link, (
              f"{ctx}: the purple 'Continue to step 1' branch must not link "
              f"anywhere, got {link!r}"
          )
          assert link.rstrip().endswith('"")'), (
              f"{ctx}: the false/purple branch of the resume link must be the "
              f'empty string (""), got {link!r}'
          )

          # Base link fill must NOT be the unconditional yellow jump — it
          # matches the purple row and only flips yellow via CF when parked.
          assert not (h["link_fill"] and h["link_fill"].endswith(JUMP)), (
              f"{ctx}: resume link cell must not be solid-yellow ({JUMP}) by "
              f"default — that signals a jump affordance on a purple skip"
          )

          # The yellow jump must still appear when the frame actually parked
          # here: a CF rule covering the link cell flips it to OP_JUMP_FILL.
          jump_rules = [f for f, c in h["link_cf"] if c and c.endswith(JUMP)]
          assert jump_rules, (
              f"{ctx}: resume link cell needs a CF rule flipping it to "
              f"OP_JUMP_FILL ({JUMP}) so the jump still surfaces when parked, "
              f"got {h['link_cf']!r}"
          )

      print("OK", len(hits), "resume row(s) verified")
    PY
    check_out, st = Open3.capture2e("python3", script)
    assert st.success?, "resume-link check failed: #{check_out}"
  ensure
    FileUtils.rm_f(File.join(@tmp_dir, "check_resume_link.py"))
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
      full_xml = full_xml.scrub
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
      full_xml = full_xml.scrub
      assert status.success?

      # Back-button must short-circuit on Exit_code = "stdin" — the
      # pause sentinel — before falling through to the CallStack-empty
      # and active-frame branches. Without this the user walks past the
      # pause into an empty Set R[a] step.
      assert_includes full_xml, 'IF(Exit_code="stdin"',
        "back-button must short-circuit on Exit_code = stdin"
      assert_includes full_xml, "Nav_paused",
        "back-button must reference Nav_paused when Exit_code = stdin"

      # The Done sheet is unified to two outcomes. The in-between resume
      # state (CLI wrote stdin back, program unfinished) shows nothing but a
      # uniform "→ Next step" button; every terminal state shows the same
      # plain message. Title, body, and button all gate on the resume
      # predicate.
      assert_includes full_xml, "You are done!",
        "Done sheet must carry the unified terminal title"
      assert_includes full_xml, "You can exit the spreadsheet",
        "Done sheet must carry the unified terminal body"
      assert_includes full_xml, '&gt;0), HYPERLINK("#Nav_back_active_frame"',
        "Done sheet must carry the gated Continue button for the in-between resume state"
      assert_includes full_xml,
        'IF(AND(Exit_code&lt;&gt;"stdin", COUNTA(CallStack_irep)&gt;0)',
        "Done sheet's cells must gate on the in-between resume predicate"
      refute_includes full_xml, "Paused for stdin",
        "the per-state paused wording was unified away"
    ensure
      FileUtils.rm_f(src)
      FileUtils.rm_f(out)
    end
  end

  def test_done_sheet_static_when_program_does_not_use_gets
    # Programs that never call gets get a flat static Done sheet — no
    # formula machinery, no Continue button, just the unified terminal
    # message. Keeps the deliverable simple for the common case.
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
    full_xml = full_xml.scrub
    assert status.success?

    # No dynamic title formula in the non-gets case — the title is the
    # static "You are done!" string, not an =IF(...).
    assert_includes full_xml, "You are done!",
      "the static Done sheet must show the unified terminal title"
    assert_includes full_xml, "You can exit the spreadsheet",
      "the static Done sheet must show the unified terminal body"
    refute_includes full_xml, "Paused for stdin",
      "non-stdin programs shouldn't carry the paused-state label on Done"
    refute_includes full_xml, '&gt;0), HYPERLINK("#Nav_back_active_frame"',
      "non-stdin programs shouldn't carry the gated Continue button"
  end

  def test_back_button_routes_segment_state_to_nav_segment
    # With --segment-steps the back-button leads with a Segment_fires branch.
    # Every state now shows the uniform "→ Next step" label, so the segment
    # routing is only visible in the formula: the fenced state must target
    # Nav_segment. (The recalc behaviour of Segment_fires is covered by
    # test_formula_segment.rb.)
    src = File.join(@tmp_dir, "segment_routing.rb")
    out = File.join(@tmp_dir, "segment_routing.xlsx")
    File.write(src, "puts 1\n")
    begin
      output, status = Open3.capture2e("ruby", BIN, "compile", src,
                                       "--segment-steps", "2", "-o", out)
      assert status.success?, "CLI failed: #{output}"

      full_xml, status = Open3.capture2("unzip", "-p", out)
      full_xml = full_xml.scrub
      assert status.success?

      assert_includes full_xml, 'IF(Segment_fires, HYPERLINK("#Nav_segment"',
        "segmented workbook's back-button must route the fenced state to Nav_segment"
    ensure
      FileUtils.rm_f(src)
      FileUtils.rm_f(out)
    end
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
      full_xml = full_xml.scrub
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
                desc = ws.cell(row=r, column=4).value   # Description (D)
                if not isinstance(desc, str) or target_phrase not in desc:
                    continue
                value_cell = ws.cell(row=r, column=6)   # Value (F) — Type col (E) sits before it
                link_cell = ws.cell(row=r, column=10)   # Links (J)
                hits.append((name, r, desc, value_cell.value, link_cell.value))
        assert hits, "no 'proc_id (the receiver' step found — block dispatch ritual missing?"
        for name, r, desc, val, link in hits:
            assert isinstance(val, str) and "Editable_R" in val and val.startswith("="), (
                f"{name}!F{r}: block-dispatch proc_id must carry the receiver "
                f"formula (=...Editable_R<n>), got {val!r}"
            )
            assert link, (
                f"{name}!J{r}: block-dispatch proc_id must keep its navigation link, "
                f"got {link!r}"
            )
        print("OK", len(hits), "non-inert proc_id step(s) verified")
      PY
      check_out, st = Open3.capture2e("python3", script)
      assert st.success?, "non-inert proc_id check failed: #{check_out}"
    ensure
      FileUtils.rm_f(src)
      FileUtils.rm_f(out)
      FileUtils.rm_f(File.join(@tmp_dir, "check_proc_id_block.py"))
    end
  end

  def test_ivar_keys_are_paste_safe_not_bare_at_prefix
    # An instance-variable key like `@count` is a value the human COPIES into
    # the ObjectHeap. Excel treats a cell entry whose first char is `@` as a
    # formula, so a bare `@count` mis-parses and the row breaks on paste. The
    # generator must emit such values paste-safe (="@count") — displays
    # @count, but pastes as an explicit text value Excel won't reinterpret.
    src = File.join(@tmp_dir, "ivar.rb")
    out = File.join(@tmp_dir, "ivar.xlsx")
    File.write(src, <<~RUBY)
      class Box
        def initialize(n)
          @count = n
        end
      end
    RUBY
    begin
      output, status = Open3.capture2e("ruby", BIN, "compile", src, "-o", out)
      assert status.success?, output

      script = File.join(@tmp_dir, "check_paste_safe.py")
      File.write(script, <<~PY)
        from openpyxl import load_workbook
        wb = load_workbook(#{out.inspect}, data_only=False)
        bare = []
        for ws in wb.worksheets:
            for r in ws.iter_rows():
                for c in r:
                    v = c.value
                    if isinstance(v, str) and v.startswith("@"):
                        bare.append(f"{ws.title}!{c.coordinate}={v!r}")
        assert not bare, "bare @-leading cells break on paste in Excel: " + "; ".join(bare)
        # ...and the @count key IS present, emitted in the paste-safe form:
        safe = any(
            isinstance(c.value, str) and c.value == '="@count"'
            for ws in wb.worksheets for rr in ws.iter_rows() for c in rr
        )
        assert safe, 'expected the @count ivar key emitted paste-safe as ="@count"'
        print("OK paste-safe")
      PY
      out_check, st = Open3.capture2e("python3", script)
      assert st.success?, "paste-safe check failed: #{out_check}"
    ensure
      FileUtils.rm_f(src)
      FileUtils.rm_f(out)
      FileUtils.rm_f(File.join(@tmp_dir, "check_paste_safe.py"))
    end
  end
end
