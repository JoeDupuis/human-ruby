require_relative "formula_eval/harness"

# Subsystem: Registers (Editable_R) + the idempotent-skip step descriptions
# that key off a register's current value.
#
# These prove the *recalculated* behavior, not just the formula text:
#   - a register-copy formula resolves its named range to the right cell
#   - the idempotent-skip description flips text AND fill when the
#     destination register already holds the step's value
class TestFormulaRegisters < FormulaEvalTest
  # `n = 3; m = n` -> step "MOVE R3 R1" emits the lone `=Editable_R1` cell.
  SRC = "n = 3\nm = n\nputs m\n".freeze

  def test_move_step_resolves_editable_register_named_range
    r = evaluate(
      source: SRC,
      writes: { "Editable_R1" => "hello" },
      locate: { move: { sheet: "irep_main", contains: "=Editable_R1" } },
      values: [:move],
    )
    assert_equal "hello", r[:values]["move"],
      "MOVE's =Editable_R1 must resolve to irep_main!D8 after recalc"
  end

  def test_editable_register_named_range_round_trips
    # Harness sanity: the sheet-scoped Editable_R3 name resolves to a real
    # cell and survives a recalc round-trip.
    v = evaluate(source: SRC, writes: { "Editable_R3" => 42 },
                 values: ["Editable_R3"])[:values]["Editable_R3"]
    assert_equal 42, v
  end

  def test_idempotent_skip_flips_text_and_fill_when_register_holds_value
    # Step 1 is "Set R3 to: 3". Pre-filling R3 (=Editable_R3 -> D10) with 3
    # must flip the description to the skip sentence and tint the row :skip.
    r = evaluate(
      source: SRC,
      writes: { "Editable_R3" => 3 },
      locate: { step1: { sheet: "irep_main", contains: '=LOWER($E$23&"")' } },
      values: [:step1],
      colors: [:step1],
    )
    assert_equal "`R3` already holds 3 — continue to next step ↓",
      r[:values]["step1"]
    assert_equal :skip, r[:colors]["step1"]["name"],
      "row should tint :skip (#E2DAF0) once the register already holds it"
  end

  def test_step_shows_action_and_no_skip_tint_when_register_blank
    r = evaluate(
      source: SRC,
      locate: { step1: { sheet: "irep_main", contains: '=LOWER($E$23&"")' } },
      values: [:step1],
      colors: [:step1],
    )
    assert_equal "Set R3 to:", r[:values]["step1"]
    refute_equal :skip, r[:colors]["step1"] && r[:colors]["step1"]["name"],
      "a blank register must not pre-flip the step to skip"
  end
end
