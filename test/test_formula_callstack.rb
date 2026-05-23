require_relative "formula_eval/harness"
require "tmpdir"

class TestFormulaCallStack < FormulaEvalTest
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

  # CallStack data columns (first_data_row = 6):
  #   B frame_id | C irep | D base | E parked | F proc_id | G return_into |
  #   H ready
  # A simulated mid-recursion stack: main(ready) -> factorial#2(ready)
  # -> factorial#3 half-pushed (NOT ready, deeper frame_id).
  STACK = {
    "CallStack!B6" => 1, "CallStack!C6" => "main",      "CallStack!D6" => 0,  "CallStack!H6" => "✓",
    "CallStack!B7" => 2, "CallStack!C7" => "factorial", "CallStack!D7" => 16, "CallStack!H7" => "✓",
    "CallStack!B8" => 3, "CallStack!C8" => "factorial", "CallStack!D8" => 48, # H8 blank => NOT ready
  }.freeze


  def test_recursive_push_frame_id_anchors_on_deepest_ready_frame
    r = evaluate(
      source: SRC,
      writes: STACK,
      locate: { fid: { sheet: "irep_factorial", contains: "=MAX(CallStack_ready_fid) + 1" } },
      values: [:fid],
    )
    # ready frames are 1 and 2 (frame 3 has no ready bit) -> next id is 3,
    # NOT 4 (would mean it anchored on MAX(frame_id)=3 incl. the half push).
    assert_equal 3, r[:values]["fid"],
      "new frame_id must be (deepest READY frame)+1, ignoring the not-ready frame 3"
  end

  def test_recursive_push_base_offset_anchors_on_deepest_ready_frame
    r = evaluate(
      source: SRC,
      writes: STACK,
      locate: { base: { sheet: "irep_factorial",
                         contains: "=INDEX(CallStack_base, MATCH(MAX(CallStack_ready_fid), CallStack_frame_id, 0))" } },
      values: [:base],
    )
    # base of frame_id 2 (=16) + nregs(4)*8 = 48; must not pick frame 3's
    # base (48) which would give 80.
    assert_equal 48, r[:values]["base"],
      "new base must anchor on the deepest ready frame's base (16) + 4*8"
  end
end
