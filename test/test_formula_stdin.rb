require_relative "formula_eval/harness"

# Subsystem: stdin — `gets` becomes a 2-substep primitive on the stdout
# sheet. The user types one input line per `Stdin_data` cell; substep 2's
# Set R[a] formula resolves `=IFERROR(INDEX(Stdin_data, COUNTA(Stdin_data)), "")`
# to the latest typed line. Because INDEX uses COUNTA, every subsequent
# `gets` reads whatever the user just appended — no per-call cursor required.
#
# These cases verify the formula's behavior under three states:
#  1. Empty Stdin (no user input yet) → "" via the IFERROR fallback.
#  2. One Stdin line filled         → that line.
#  3. Two Stdin lines filled         → the SECOND (latest) line, matching the
#     intended runtime semantics where each `gets` consumes the just-typed row.
class TestFormulaStdin < FormulaEvalTest
  GETS_SRC = "x = gets\nputs x\n".freeze

  def test_gets_index_returns_empty_when_no_input
    # openpyxl normalizes an empty-string cell to None when reading data_only,
    # so the IFERROR fallback's "" surfaces as nil here. What matters is that
    # we do NOT propagate the underlying INDEX(range, 0) #N/A error.
    r = evaluate(
      source: GETS_SRC,
      writes: {},
      locate: { gets_set: { sheet: "irep_main",
                            contains: "INDEX(Stdin_data, COUNTA(Stdin_data))",
                            nth: 0 } },
      values: [:gets_set],
    )
    assert_nil r[:values]["gets_set"],
      "with no stdin lines, the IFERROR fallback should swallow the INDEX " \
      "error and yield empty (read back as nil by openpyxl)"
  end

  def test_gets_index_returns_only_filled_line
    r = evaluate(
      source: GETS_SRC,
      writes: { "stdout!A9" => "hello world" },
      locate: { gets_set: { sheet: "irep_main",
                            contains: "INDEX(Stdin_data, COUNTA(Stdin_data))",
                            nth: 0 } },
      values: [:gets_set],
    )
    assert_equal "hello world", r[:values]["gets_set"],
      "with one stdin line filled, gets should resolve to that exact line"
  end

  def test_gets_index_returns_latest_line_with_multiple_filled
    # Two lines filled means the user has typed for two gets calls in
    # sequence. The CURRENT gets-step's INDEX(Stdin_data, COUNTA(...))
    # reads the latest — i.e. the input the user just provided.
    r = evaluate(
      source: GETS_SRC,
      writes: {
        "stdout!A9"  => "first",
        "stdout!A10" => "second",
      },
      locate: { gets_set: { sheet: "irep_main",
                            contains: "INDEX(Stdin_data, COUNTA(Stdin_data))",
                            nth: 0 } },
      values: [:gets_set],
    )
    assert_equal "second", r[:values]["gets_set"],
      "INDEX(Stdin_data, COUNTA) must read the most recently filled row"
  end

  # `gets.chomp` is the canonical idiom; chomp's formula must strip a
  # trailing CHAR(10) when one is present and otherwise pass the value
  # through unchanged. Two cases verify both branches of the IF.
  def test_chomp_strips_trailing_newline
    r = evaluate(
      source: "x = gets.chomp\nputs x\n",
      writes: { "Editable_R2" => "hello\n" },
      locate: { chomp_set: { sheet: "irep_main",
                              contains: "RIGHT(Editable_R2, 1)=CHAR(10)",
                              nth: 0 } },
      values: [:chomp_set],
    )
    assert_equal "hello", r[:values]["chomp_set"],
      "chomp must strip a trailing CHAR(10) from R2"
  end

  def test_chomp_is_noop_without_trailing_newline
    r = evaluate(
      source: "x = gets.chomp\nputs x\n",
      writes: { "Editable_R2" => "hello" },
      locate: { chomp_set: { sheet: "irep_main",
                              contains: "RIGHT(Editable_R2, 1)=CHAR(10)",
                              nth: 0 } },
      values: [:chomp_set],
    )
    assert_equal "hello", r[:values]["chomp_set"],
      "chomp on a string without trailing newline must be a no-op"
  end
end
