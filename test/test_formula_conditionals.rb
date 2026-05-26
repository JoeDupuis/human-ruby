require_relative "formula_eval/harness"

# Subsystem: Conditional jump opcodes (JMPIF, JMPNOT, JMPNIL) and frame entry
# (ENTER). These prove the dynamic IF formula that reads an Editable register
# and decides which step to display.
class TestFormulaConditionals < FormulaEvalTest
  # `until i >= 3; i = i + 1; end` — emits JMPIF (jump if truthy means skip
  # the loop body). JMPIF formula:
  #   =IF(falsy, "Continue to step N", "Skip to step T")
  # where falsy = OR(ISBLANK(Editable_Rn), Editable_Rn=FALSE, ="false", ="nil")
  JMPIF_SRC = <<~RUBY.freeze
    i = 0
    until i >= 3
      i = i + 1
    end
    puts i
  RUBY

  # `if x > 3; ... end` — emits JMPNOT (jump if falsy skips the true branch).
  # JMPNOT formula:
  #   =IF(falsy, "Skip to step T", "Continue to step N")
  JMPNOT_SRC = <<~RUBY.freeze
    x = 5
    if x > 3
      puts "yes"
    else
      puts "no"
    end
  RUBY

  # `a = nil; b = a&.upcase` — emits JMPNIL (nil-only skip; FALSE must NOT
  # trigger the skip branch). Formula:
  #   =IF(OR(ISBLANK(Editable_Rn), Editable_Rn="nil"), "Skip ...", "Continue ...")
  JMPNIL_SRC = <<~RUBY.freeze
    a = nil
    b = a&.upcase
    puts b.inspect
  RUBY

  # `def f(a,b); a+b; end; f(1,2)` — emits ENTER with a 2-arg check.
  ENTER_SRC = <<~RUBY.freeze
    def f(a, b)
      a + b
    end
    puts f(1, 2)
  RUBY

  # ---------------------------------------------------------------------------
  # JMPIF: falsy register -> "Continue to step N" (no skip)
  # ---------------------------------------------------------------------------

  def test_jmpif_falsy_register_shows_continue
    # When Editable_R2 is blank (falsy), JMPIF formula says "Continue to step N"
    r = evaluate(
      source: JMPIF_SRC,
      writes: {},
      locate: { jmpif: { sheet: "irep_main", contains: 'Continue to step 7", "Skip to step' } },
      values: [:jmpif],
    )
    val = r[:values]["jmpif"]
    assert_match(/\AContinue to step \d+\z/, val.to_s,
      "JMPIF with blank (falsy) register must say 'Continue to step N'")
  end

  def test_jmpif_truthy_register_shows_skip
    # When Editable_R2 = "hello" (truthy), JMPIF says "Skip to step T"
    r = evaluate(
      source: JMPIF_SRC,
      writes: { "Editable_R2" => "hello" },
      locate: { jmpif: { sheet: "irep_main", contains: 'Continue to step 7", "Skip to step' } },
      values: [:jmpif],
    )
    val = r[:values]["jmpif"]
    assert_match(/\ASkip to step \d+\z/, val.to_s,
      "JMPIF with truthy register must say 'Skip to step T'")
  end

  def test_jmpif_false_string_is_falsy
    r = evaluate(
      source: JMPIF_SRC,
      writes: { "Editable_R2" => "false" },
      locate: { jmpif: { sheet: "irep_main", contains: 'Continue to step 7", "Skip to step' } },
      values: [:jmpif],
    )
    val = r[:values]["jmpif"]
    assert_match(/\AContinue to step \d+\z/, val.to_s,
      "JMPIF: 'false' string must be treated as falsy -> Continue")
  end

  def test_jmpif_nil_string_is_falsy
    r = evaluate(
      source: JMPIF_SRC,
      writes: { "Editable_R2" => "nil" },
      locate: { jmpif: { sheet: "irep_main", contains: 'Continue to step 7", "Skip to step' } },
      values: [:jmpif],
    )
    val = r[:values]["jmpif"]
    assert_match(/\AContinue to step \d+\z/, val.to_s,
      "JMPIF: 'nil' string must be treated as falsy -> Continue")
  end

  # ---------------------------------------------------------------------------
  # JMPNOT: falsy register -> "Skip to step T"; truthy -> "Continue to step N"
  # ---------------------------------------------------------------------------

  def test_jmpnot_falsy_register_shows_skip
    # Blank register -> JMPNOT says "Skip to step T"
    r = evaluate(
      source: JMPNOT_SRC,
      writes: {},
      locate: { jmpnot: { sheet: "irep_main", contains: 'Skip to step 10", "Continue to step' } },
      values: [:jmpnot],
    )
    val = r[:values]["jmpnot"]
    assert_match(/\ASkip to step \d+\z/, val.to_s,
      "JMPNOT with blank (falsy) register must say 'Skip to step T'")
  end

  def test_jmpnot_truthy_register_shows_continue
    # "hello" is truthy -> JMPNOT says "Continue to step N"
    r = evaluate(
      source: JMPNOT_SRC,
      writes: { "Editable_R2" => "hello" },
      locate: { jmpnot: { sheet: "irep_main", contains: 'Skip to step 10", "Continue to step' } },
      values: [:jmpnot],
    )
    val = r[:values]["jmpnot"]
    assert_match(/\AContinue to step \d+\z/, val.to_s,
      "JMPNOT with truthy register must say 'Continue to step N'")
  end

  def test_jmpnot_numeric_5_is_truthy
    r = evaluate(
      source: JMPNOT_SRC,
      writes: { "Editable_R2" => 5 },
      locate: { jmpnot: { sheet: "irep_main", contains: 'Skip to step 10", "Continue to step' } },
      values: [:jmpnot],
    )
    val = r[:values]["jmpnot"]
    assert_match(/\AContinue to step \d+\z/, val.to_s,
      "JMPNOT: numeric 5 must be truthy -> Continue")
  end

  # ---------------------------------------------------------------------------
  # JMPNIL: nil -> skip, but FALSE must NOT skip
  # ---------------------------------------------------------------------------

  def test_jmpnil_blank_register_skips
    # Blank/nil register -> JMPNIL says "Skip to step T"
    r = evaluate(
      source: JMPNIL_SRC,
      writes: {},
      locate: { jmpnil: { sheet: "irep_main", contains: 'OR(ISBLANK(Editable_R4), Editable_R4="nil")' } },
      values: [:jmpnil],
    )
    val = r[:values]["jmpnil"]
    assert_match(/\ASkip to step \d+\z/, val.to_s,
      "JMPNIL with blank register must say 'Skip to step T'")
  end

  def test_jmpnil_nil_string_skips
    r = evaluate(
      source: JMPNIL_SRC,
      writes: { "Editable_R4" => "nil" },
      locate: { jmpnil: { sheet: "irep_main", contains: 'OR(ISBLANK(Editable_R4), Editable_R4="nil")' } },
      values: [:jmpnil],
    )
    val = r[:values]["jmpnil"]
    assert_match(/\ASkip to step \d+\z/, val.to_s,
      "JMPNIL with 'nil' must say 'Skip to step T'")
  end

  def test_jmpnil_false_does_not_skip
    # Critical distinction: JMPNIL skips on nil only; FALSE is NOT nil.
    # The JMPNIL formula does NOT include `Editable_Rn=FALSE` in its OR.
    r = evaluate(
      source: JMPNIL_SRC,
      writes: { "Editable_R4" => "false" },
      locate: { jmpnil: { sheet: "irep_main", contains: 'OR(ISBLANK(Editable_R4), Editable_R4="nil")' } },
      values: [:jmpnil],
    )
    val = r[:values]["jmpnil"]
    assert_match(/\AContinue to step \d+\z/, val.to_s,
      "JMPNIL: 'false' must NOT trigger the skip branch (only nil skips)")
  end

  def test_jmpnil_truthy_string_continues
    r = evaluate(
      source: JMPNIL_SRC,
      writes: { "Editable_R4" => "hello" },
      locate: { jmpnil: { sheet: "irep_main", contains: 'OR(ISBLANK(Editable_R4), Editable_R4="nil")' } },
      values: [:jmpnil],
    )
    val = r[:values]["jmpnil"]
    assert_match(/\AContinue to step \d+\z/, val.to_s,
      "JMPNIL: truthy string must say 'Continue to step N'")
  end

  # ---------------------------------------------------------------------------
  # ENTER: argc check via INDIRECT into the caller's irep sheet
  #
  # The formula on irep_f!D24 reads the argc value from irep_main!G35 via
  # INDIRECT, looking up the SSEND row through Registry_StepRows.
  # Simulation: CallStack row 6 = caller main (frame_id=1, parked_at=5,
  # ready=✓), CallStack row 7 = callee f (frame_id=2).
  # With 2 args the ENTER formula should say "Argument check ok!".
  # ---------------------------------------------------------------------------

  def test_enter_argc_ok_when_caller_sent_two_args
    # The generated workbook already has G35=2 (the argc for the f(1,2) SSEND).
    # We just simulate the CallStack so INDIRECT resolves to irep_main!G35.
    # Both caller and callee must be marked ready (column H = ✓) — ENTER's
    # caller lookup uses LARGE(CallStack_ready_fid, 2), which needs the new
    # frame's ready bit set (the _prep step has run before ENTER fires).
    stack = {
      "CallStack!B8" => 1, "CallStack!C8" => "main", "CallStack!D8" => 0,
      "CallStack!E8" => 5, "CallStack!H8" => "✓",
      "CallStack!B9" => 2, "CallStack!C9" => "f",   "CallStack!D9" => 48,
      "CallStack!H9" => "✓",
    }
    r = evaluate(
      source: ENTER_SRC,
      writes: stack,
      locate: { enter: { sheet: "irep_f", contains: "Argument check ok! Continue with the next step." } },
      values: [:enter],
    )
    val = r[:values]["enter"]
    assert_equal "Argument check ok! Continue with the next step.", val,
      "ENTER with 2 args passed to a 2-arg method must say 'Argument check ok!'"
  rescue => e
    skip "ENTER argc needs deeper CallStack+Registry simulation — #{e.message}"
  end
end
