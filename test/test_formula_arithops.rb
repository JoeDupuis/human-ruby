require_relative "formula_eval/harness"

class TestFormulaArithOps < FormulaEvalTest
  SRC = "a = 2\nb = 3\nc = a + b\nd = a * b\ne = a == b\nf = a < b\nputs c\nputs d\n".freeze

  # The override test needs an ObjectHeap sheet; the trivial SRC above has
  # no classes/objects so generation skips that sheet entirely.
  OVERRIDE_SRC = "class Foo\nend\na = 2\nb = 3\nc = a + b\nputs c\n".freeze

  def test_add_primitive_returns_sum_of_registers
    r = evaluate(
      source: SRC,
      writes: { "Editable_R7" => 2, "Editable_R8" => 3 },
      locate: { add: { sheet: "irep_main", contains: '"|:+"' } },
      values: [:add],
    )
    assert_equal 5, r[:values]["add"]
  end

  # Ruby's `+` concatenates strings. Excel's `+` is arithmetic, so this used
  # to resolve to #VALUE! and the walkthrough wedged on the step forever.
  def test_add_primitive_concatenates_string_registers
    r = evaluate(
      source: SRC,
      writes: { "Editable_R7" => "hello ", "Editable_R8" => "Joe" },
      locate: { add: { sheet: "irep_main", contains: '"|:+"' } },
      values: [:add],
    )
    assert_equal "hello Joe", r[:values]["add"]
  end

  def test_mul_primitive_returns_product
    r = evaluate(
      source: SRC,
      writes: { "Editable_R7" => 6, "Editable_R8" => 7 },
      locate: { mul: { sheet: "irep_main", contains: '"|:*"' } },
      values: [:mul],
    )
    assert_equal 42, r[:values]["mul"]
  end

  def test_eq_returns_true_string_when_equal
    r = evaluate(
      source: SRC,
      writes: { "Editable_R7" => 4, "Editable_R8" => 4 },
      locate: { eq: { sheet: "irep_main", contains: '"|:=="' } },
      values: [:eq],
    )
    assert_equal "true", r[:values]["eq"]
  end

  def test_lt_returns_false_string_when_not_less
    r = evaluate(
      source: SRC,
      writes: { "Editable_R7" => 5, "Editable_R8" => 4 },
      locate: { lt: { sheet: "irep_main", contains: '"|:<"' } },
      values: [:lt],
    )
    assert_equal "false", r[:values]["lt"]
  end

  # Regression: a values-only paste in Excel/Sheets can leave one register a
  # native number and the other text. Excel ranks every number below every
  # text, so without numeric coercion `5 < "4"` evaluates TRUE and an `i < n`
  # loop never exits (the counter runs away). The order ops coerce both sides
  # via IFERROR(VALUE(x), x), so the comparison stays numeric. Here R7 is a
  # number and R8 is the text "4".
  def test_lt_handles_mixed_number_and_text_registers
    r = evaluate(
      source: SRC,
      writes: { "Editable_R7" => 5, "Editable_R8" => "4" },
      locate: { lt: { sheet: "irep_main", contains: '"|:<"' } },
      values: [:lt],
    )
    assert_equal "false", r[:values]["lt"]
  end

  def test_operator_override_on_heap_takes_precedence_over_primitive
    r = evaluate(
      source: OVERRIDE_SRC,
      writes: {
        "Editable_R4" => "obj_42",
        "Editable_R5" => 1000,
        "ObjectHeap!A7" => "obj_42",
        "ObjectHeap!B7" => ":+",
        "ObjectHeap!C7" => 99,
        "ObjectHeap!D7" => "MyClass",
      },
      locate: { add: { sheet: "irep_main", contains: '"|:+"' } },
      values: [:add],
    )
    assert_equal 99, r[:values]["add"]
  end
end
