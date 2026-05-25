require_relative "formula_eval/harness"

# Subsystem: type-coercion primitives (to_i, to_f, to_s).
#
# These render as inline formulas (TRUNC + VALUE for to_i, VALUE for to_f,
# leading-colon stripping for to_s) rather than prose. The previous prose
# form left the value cell empty, so the renderer would slap an "x"
# placeholder there and a hyperlink in the links column — actively
# misleading the user into pasting "x" into the destination register.
class TestFormulaCoercions < FormulaEvalTest
  TO_I_SRC = "x = ARGV[0].to_i\nputs x\n".freeze
  TO_F_SRC = "x = ARGV[0].to_f\nputs x\n".freeze
  TO_S_SRC = "x = ARGV[0].to_s\nputs x\n".freeze

  TO_I_LOCATE = { coerce: { sheet: "irep_main",
                             contains: "=IFERROR(TRUNC(VALUE(Editable_R",
                             nth: 0 } }.freeze
  TO_F_LOCATE = { coerce: { sheet: "irep_main",
                             contains: "=IFERROR(VALUE(Editable_R",
                             nth: 0 } }.freeze
  # render_puts also embeds the colon-strip pattern (its reg_to_s_expr
  # helper). The `&""` text-coercion is unique to render_to_s, so use it
  # as the discriminator.
  TO_S_LOCATE = { coerce: { sheet: "irep_main",
                             contains: 'Editable_R2&""',
                             nth: 0 } }.freeze

  # The receiver register that to_i / to_f / to_s operates on. For
  # `ARGV[0].to_i` the bytecode is:
  #   GETCONST R2 ARGV; LOADI_0 R3 (0); SEND R2 :[] n=1; SEND0 R2 :to_i
  # so the to_i formula reads Editable_R2.
  RECEIVER_REG = "Editable_R2".freeze

  # --- to_i --------------------------------------------------------------

  def test_to_i_truncates_positive_float_toward_zero
    r = evaluate(
      source: TO_I_SRC,
      compile_flags: ["--inputs", "3.7"],
      writes: { RECEIVER_REG => 3.7 },
      locate: TO_I_LOCATE,
      values: [:coerce],
    )
    assert_equal 3, r[:values]["coerce"],
      "to_i must drop the fractional part of a positive float (3.7 → 3)"
  end

  def test_to_i_truncates_negative_float_toward_zero
    # Ruby: (-3.7).to_i == -3 (not -4). Excel's INT would floor to -4, so
    # the formula must use TRUNC.
    r = evaluate(
      source: TO_I_SRC,
      compile_flags: ["--inputs", "-3.7"],
      writes: { RECEIVER_REG => -3.7 },
      locate: TO_I_LOCATE,
      values: [:coerce],
    )
    assert_equal(-3, r[:values]["coerce"],
      "to_i must truncate toward zero, not floor (Ruby: (-3.7).to_i == -3)")
  end

  def test_to_i_parses_numeric_string
    r = evaluate(
      source: TO_I_SRC,
      compile_flags: ["--inputs", "42"],
      writes: { RECEIVER_REG => "42" },
      locate: TO_I_LOCATE,
      values: [:coerce],
    )
    assert_equal 42, r[:values]["coerce"]
  end

  def test_to_i_non_numeric_string_returns_zero
    # Ruby: "abc".to_i == 0. The IFERROR fallback delivers the same.
    r = evaluate(
      source: TO_I_SRC,
      compile_flags: ["--inputs", "abc"],
      writes: { RECEIVER_REG => "abc" },
      locate: TO_I_LOCATE,
      values: [:coerce],
    )
    assert_equal 0, r[:values]["coerce"],
      "non-numeric string must fall back to 0 (matches Ruby's String#to_i)"
  end

  # --- to_f --------------------------------------------------------------

  def test_to_f_parses_decimal_string
    r = evaluate(
      source: TO_F_SRC,
      compile_flags: ["--inputs", "3.14"],
      writes: { RECEIVER_REG => "3.14" },
      locate: TO_F_LOCATE,
      values: [:coerce],
    )
    assert_in_delta 3.14, r[:values]["coerce"], 1e-9
  end

  def test_to_f_non_numeric_string_returns_zero
    r = evaluate(
      source: TO_F_SRC,
      compile_flags: ["--inputs", "abc"],
      writes: { RECEIVER_REG => "abc" },
      locate: TO_F_LOCATE,
      values: [:coerce],
    )
    assert_equal 0, r[:values]["coerce"]
  end

  # --- to_s --------------------------------------------------------------

  def test_to_s_strips_leading_colon_from_symbol
    # In-VM symbols round-trip in registers as `:foo`. Ruby's `to_s`
    # drops the leading colon — the formula must do the same.
    r = evaluate(
      source: TO_S_SRC,
      compile_flags: ["--inputs", "ignored"],
      writes: { RECEIVER_REG => ":hello" },
      locate: TO_S_LOCATE,
      values: [:coerce],
    )
    assert_equal "hello", r[:values]["coerce"]
  end

  def test_to_s_coerces_number_to_text
    r = evaluate(
      source: TO_S_SRC,
      compile_flags: ["--inputs", "ignored"],
      writes: { RECEIVER_REG => 42 },
      locate: TO_S_LOCATE,
      values: [:coerce],
    )
    # openpyxl returns numeric cells as numbers regardless of TEXT formatting,
    # but the `&""` coercion guarantees Excel treats the result as a string —
    # important for downstream STRCAT etc. The recalc round-trip preserves
    # the digits.
    assert_equal "42", r[:values]["coerce"].to_s
  end
end
