require "minitest/autorun"
require "fileutils"
require "open3"

class TestE2E < Minitest::Test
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
    # The ENTER argc lookup is the only formula that uses MATCH(MAX(frame_id)-1
    # to identify the caller. After the caller_irep is interpolated, the
    # column letter follows as "'!<COL>". Default raw-ops mode → argc at col G.
    # `[^<]` keeps the match within a single formula's text content
    # (cell formulas can't contain `<` — those start XML tags).
    assert_match(%r{MATCH\(MAX\(CallStack_frame_id\)-1[^<]+?'!G"}, full_xml,
      "ENTER's argc lookup should reference column G in default raw-ops mode")
    refute_match(%r{MATCH\(MAX\(CallStack_frame_id\)-1[^<]+?'!F"}, full_xml,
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

    # SEND ritual's new-CallStack-row set sub-steps (frame_id / irep /
    # base_offset / return_into_reg) anchor on the new frame's frame_id
    # (MATCH against CallStack_frame_id) — stable, unique, no dupe edge.
    assert_includes full_xml,
      %q{frame_id already set on the new CallStack row},
      "CallStack frame_id set should flip on row-exists"
    assert_includes full_xml,
      %q{irep already set on the new CallStack row},
      "CallStack irep set should flip when the new row's irep matches"
    assert_includes full_xml,
      %q{return_into_reg already set on the new CallStack row},
      "CallStack return_into_reg set should flip when it matches"
    assert_match(
      %r{<cfRule type="expression"[^>]*><formula>ISNUMBER\(MATCH\(\$[A-Z]+\$\d+, CallStack_frame_id, 0\)\)</formula>},
      full_xml,
      "frame_id set needs ISNUMBER(MATCH(<fid>, CallStack_frame_id, 0))")
    assert_match(
      %r{<formula>IFERROR\(LOWER\(INDEX\(CallStack_irep, MATCH\(\$[A-Z]+\$\d+, CallStack_frame_id, 0\)\)&amp;""\)=LOWER\(},
      full_xml,
      "irep set needs IFERROR(LOWER(INDEX(CallStack_irep, MATCH(<fid>,…))&\"\")=LOWER(…))")
  end

  def test_enter_argc_placeholder_resolves_in_no_raw_ops_mode
    output, status = Open3.capture2e("ruby", BIN, "compile", DEMO, "-o", @out_path, "--no-raw-ops")
    assert status.success?, "CLI failed: #{output}"

    full_xml, status = Open3.capture2("unzip", "-p", @out_path)
    assert status.success?

    refute_includes full_xml, "{{ARGC_COL}}"
    assert_match(%r{MATCH\(MAX\(CallStack_frame_id\)-1[^<]+?'!F"}, full_xml,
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

      # Deleting the ▶ row must also clear `ready` (B:G = 6-wide selection),
      # so a reused stack slot can't look pre-prepped.
      adc = workbook_xml[/<definedName[^>]*name="CallStack_active_data_cells"[^>]*>(.*?)<\/definedName>/m, 1]
      refute_nil adc
      assert_includes adc, "0, 1, 6)", "active-row selection must span B:G (include ready)"
    ensure
      FileUtils.rm_f(src)
      FileUtils.rm_f(out)
    end
  end
end
