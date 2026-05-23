require_relative "formula_eval/harness"

# Subsystem: VMStack sheet formulas.
#
# VMStack layout (first_data_row=4):
#   A addr  | B label (formula) | C Editable (user-fill) | D Returning (formula)
#   F IN SYNC panel | H dirty marker (formula)
#
# Named ranges: VMStack_dirty=H4:H43, VMStack_editable=C4:C43,
#   VMStack_returning=D4:D43, VMStack_label=B4:B43.
#
# The Label (B) and Returning (D) columns read from CallStack to resolve which
# irep is active and what register each address maps to.
class TestFormulaVmstack < FormulaEvalTest
  # Minimal program with an `until` loop so we get a few registers.
  SRC = <<~RUBY.freeze
    i = 0
    until i >= 3
      i = i + 1
    end
    puts i
  RUBY

  # Simulated single-frame CallStack: main frame ready at base=0.
  # nregs=5 for this program (R0..R4). Row 5 in VMStack = addr 8 = R1 of main.
  MAIN_FRAME = {
    "CallStack!B6" => 1, "CallStack!C6" => "main",
    "CallStack!D6" => 0,  "CallStack!G6" => "✓",
  }.freeze

  # ---------------------------------------------------------------------------
  # IN SYNC panel (VMStack!F4)
  # Formula: =IF(SUM(VMStack_dirty)=0,"✓ IN SYNC","⚠ NOT IN SYNC")
  # Conditional format: :red when NOT IN SYNC, :green when IN SYNC.
  # ---------------------------------------------------------------------------

  def test_in_sync_panel_default_state_is_not_in_sync_with_red_color
    # With no CallStack written, D4 resolves to 0 (numeric fallback) while
    # C4="obj_0" (string, pre-populated). Type mismatch -> H4=1 -> NOT IN SYNC.
    r = evaluate(
      source: SRC,
      writes: {},
      locate: { sync: { sheet: "VMStack",
                        contains: 'IF(SUM(VMStack_dirty)=0, "✓ IN SYNC", "⚠ NOT IN SYNC")' } },
      values: [:sync],
      colors: [:sync],
    )
    assert_equal "⚠ NOT IN SYNC", r[:values]["sync"],
      "Fresh VMStack (no CallStack written) must read '⚠ NOT IN SYNC'"
    assert_equal :red, r[:colors]["sync"]["name"],
      "NOT IN SYNC panel must have :red fill"
  end

  # ---------------------------------------------------------------------------
  # Per-row dirty marker (VMStack!H<r>)
  # Formula: =IF(C<r>=D<r>, 0, 1)
  # Dirty when Editable (C) differs from Returning (D).
  # ---------------------------------------------------------------------------

  def test_dirty_marker_is_1_when_editable_differs_from_returning
    # With CallStack frame at base=0 and Editable_R1=42:
    # D5 (addr 8 = R1 of main) resolves to 42 via INDIRECT.
    # C5 is blank (0 in LibreOffice comparison) != 42 -> H5=1.
    r = evaluate(
      source: SRC,
      writes: MAIN_FRAME.merge("Editable_R1" => 42),
      locate: { dirty: { sheet: "VMStack", contains: "=IF(C5=D5, 0, 1)" } },
      values: [:dirty],
    )
    assert_equal 1, r[:values]["dirty"],
      "H5 must be 1 when C5 (blank) != D5 (42 from Editable_R1)"
  end

  def test_dirty_marker_is_0_when_editable_matches_returning
    # Write VMStack!C5=42 to match Editable_R1=42 -> H5=0 (in sync).
    r = evaluate(
      source: SRC,
      writes: MAIN_FRAME.merge("Editable_R1" => 42, "VMStack!C5" => 42),
      locate: { dirty: { sheet: "VMStack", contains: "=IF(C5=D5, 0, 1)" } },
      values: [:dirty],
    )
    assert_equal 0, r[:values]["dirty"],
      "H5 must be 0 when C5=42 matches D5=42 (paged in)"
  end

  # ---------------------------------------------------------------------------
  # VMStack Label (col B): reads the active frame and emits "<irep>.R<k>".
  # Formula (row 5, addr=8): =IFERROR(IF(AND(1*8 >= base, 1*8 < base+nregs*8),
  #   irep & ".R" & INT((8 - base)/8), ""), "")
  # ---------------------------------------------------------------------------

  def test_label_shows_irep_dot_register_for_active_frame
    # With main frame at base=0 (nregs=5), addr 8 = R1 -> label "main.R1".
    r = evaluate(
      source: SRC,
      writes: MAIN_FRAME,
      locate: { label: { sheet: "VMStack",
                         contains: 'INDEX(CallStack_irep, MATCH(MAX(CallStack_frame_id), CallStack_frame_id, 0)) & ".R" & INT((1*8 - INDEX(CallStack_base' } },
      values: [:label],
    )
    assert_equal "main.R1", r[:values]["label"],
      "VMStack label for addr=8 with main frame at base=0 must be 'main.R1'"
  end

  def test_label_is_blank_for_address_outside_active_frame
    # Addr 0 (R0 of main, nregs=5): 0*8=0, base=0, 0 < 0+5*8=40 -> in range -> "main.R0"
    # But addr beyond nregs*8 (e.g., row addr=5*8=40) should show blank.
    # With nregs=5, max addr in frame is 4*8=32. Row 9 = addr 4*8=32 = R4 = last.
    # Row 10 = addr 5*8=40 -> outside frame -> "".
    r = evaluate(
      source: SRC,
      writes: MAIN_FRAME,
      locate: { label_out: { sheet: "VMStack",
                             contains: 'INDEX(CallStack_irep, MATCH(MAX(CallStack_frame_id), CallStack_frame_id, 0)) & ".R" & INT((5*8 - INDEX(CallStack_base' } },
      values: [:label_out],
    )
    assert_equal "", r[:values]["label_out"].to_s,
      "VMStack label for addr beyond frame nregs must be blank"
  end

  # ---------------------------------------------------------------------------
  # VMStack Returning (col D): resolves to the irep's Editable_R<k> via INDIRECT.
  # ---------------------------------------------------------------------------

  def test_returning_resolves_to_register_value
    # D5 (addr=8, R1 of main) -> INDIRECT("'irep_main'!Editable_R1") = 99
    r = evaluate(
      source: SRC,
      writes: MAIN_FRAME.merge("Editable_R1" => 99),
      locate: { ret: { sheet: "VMStack",
                       contains: "INDIRECT(\"'\" & VLOOKUP(INDEX(CallStack_irep, MATCH(MAX(CallStack_frame_id), CallStack_frame_id, 0)), Registry_IREPs, 2, FALSE) & \"'!Editable_R\" & INT((1*8 -" } },
      values: [:ret],
    )
    assert_equal 99, r[:values]["ret"],
      "VMStack Returning cell for R1 must resolve to Editable_R1's value (99)"
  end

  def test_returning_resolves_r0
    # D4 (addr=0, R0 of main) -> INDIRECT("'irep_main'!Editable_R0") = "hello"
    r = evaluate(
      source: SRC,
      writes: MAIN_FRAME.merge("Editable_R0" => "hello"),
      locate: { ret0: { sheet: "VMStack",
                        contains: "INDIRECT(\"'\" & VLOOKUP(INDEX(CallStack_irep, MATCH(MAX(CallStack_frame_id), CallStack_frame_id, 0)), Registry_IREPs, 2, FALSE) & \"'!Editable_R\" & INT((0*8 -" } },
      values: [:ret0],
    )
    assert_equal "hello", r[:values]["ret0"],
      "VMStack Returning cell for R0 must resolve to Editable_R0's value ('hello')"
  end
end
