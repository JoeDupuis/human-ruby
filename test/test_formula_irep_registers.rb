require_relative "formula_eval/harness"

class TestFormulaIrepRegisters < FormulaEvalTest
  SRC = <<~RUBY.freeze
    def factorial(n)
      if n <= 1
        1
      else
        n * factorial(n - 1)
      end
    end
    puts factorial(5)
  RUBY

  # VMStack_editable = VMStack!C4:C67.
  # Index i within VMStack_editable corresponds to VMStack row (3 + i).
  # For base B and register k:  index = (B + k*8) / 8 + 1
  #   base=16, k=0  ->  (16+0)/8+1 = 3  -> VMStack!C6  (row 3+3=6)
  #   base=48, k=0  ->  (48+0)/8+1 = 7  -> VMStack!C10 (row 3+7=10)

  TWO_FACTORIAL_FRAMES = {
    "CallStack!B8" => 1, "CallStack!C8" => "main",      "CallStack!D8" => 0,  "CallStack!F8" => 1, "CallStack!G8" => "✓",
    "CallStack!B9" => 2, "CallStack!C9" => "factorial",  "CallStack!D9" => 16, "CallStack!F9" => 1, "CallStack!G9" => "✓",
    "CallStack!B10" => 3, "CallStack!C10" => "factorial",  "CallStack!D10" => 48, "CallStack!F10" => 1, "CallStack!G10" => "✓",
    "VMStack!C6"  => 111,
    "VMStack!C10" => 999,
  }.freeze

  ONE_FACTORIAL_FRAME = {
    "CallStack!B8" => 1, "CallStack!C8" => "main",     "CallStack!D8" => 0,  "CallStack!F8" => 1, "CallStack!G8" => "✓",
    "CallStack!B9" => 2, "CallStack!C9" => "factorial", "CallStack!D9" => 16, "CallStack!F9" => 1, "CallStack!G9" => "✓",
    "VMStack!C6"  => 42,
  }.freeze

  # With two factorial frames on the stack (frame_ids 2 and 3, bases 16 and
  # 48), the active frame is frame 3 (max frame_id). The Initial for R0 on
  # irep_factorial must read VMStack at index (48+0)/8+1 = 7, which is
  # VMStack!C10 = 999. If it anchored on the first "factorial" match
  # (frame 2, base 16) it would pick VMStack!C6 = 111 — wrong.
  def test_initial_column_anchors_on_active_frame_with_two_recursive_frames
    r = evaluate(
      source: SRC,
      writes: TWO_FACTORIAL_FRAMES,
      locate: {
        initial_r0: {
          sheet: "irep_factorial",
          contains: "INDEX(VMStack_editable, (INDEX(CallStack_base",
          nth: 0,
        },
      },
      values: [:initial_r0],
    )
    assert_equal 999, r[:values]["initial_r0"],
      "Initial R0 must read the ACTIVE frame's VMStack slot (999, base=48), " \
      "not the older factorial frame's slot (111, base=16)"
  end

  # Single factorial frame sanity: with only one factorial frame (frame_id=2,
  # base=16), both active-frame and first-match anchoring agree. The Initial
  # for R0 reads VMStack at index (16+0)/8+1=3 -> VMStack!C6 = 42.
  def test_initial_column_single_frame_reads_correct_vmstack_slot
    r = evaluate(
      source: SRC,
      writes: ONE_FACTORIAL_FRAME,
      locate: {
        initial_r0: {
          sheet: "irep_factorial",
          contains: "INDEX(VMStack_editable, (INDEX(CallStack_base",
          nth: 0,
        },
      },
      values: [:initial_r0],
    )
    assert_equal 42, r[:values]["initial_r0"],
      "Initial R0 with a single factorial frame must read VMStack!C6 = 42"
  end
end
