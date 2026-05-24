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


  def test_recursive_push_frame_id_sources_from_counter
    # With monotonic frame_ids, the new id sources from the NextFrameId
    # counter, independent of stack state. Recursion (even with a
    # half-pushed not-ready frame) doesn't influence the next id.
    r = evaluate(
      source: SRC,
      writes: STACK.merge("CallStack_next_frame_id" => 4),
      locate: { fid: { sheet: "irep_factorial", contains: "=CallStack_next_frame_id" } },
      values: [:fid],
    )
    assert_equal 4, r[:values]["fid"],
      "new frame_id must come from the monotonic counter cell"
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

  # Closures need each frame invocation to have a unique frame_id so that
  # `proc_<frame_id>_<step>` and `env_<frame_id>` names don't collide across
  # repeated calls. Anchoring new frame_id on MAX(live frames)+1 reuses ids
  # after a pop, which makes the second `make_counter.call` reuse `a`'s
  # proc/env → b ends up sharing a's counter. The fix: source new frame_id
  # from a monotonic counter cell that never decreases.
  CLOSURE_SRC = <<~RUBY.freeze
    make_counter = -> {
      n = 0
      -> { n = n + 1 }
    }
    a = make_counter.call
    b = make_counter.call
  RUBY

  def test_new_frame_id_is_monotonic_does_not_reuse_popped_id
    # Seed: only main is live. A previous call already consumed frame_id 1
    # (popped, gone from CallStack), so the counter has advanced to 2.
    # The next SEND's new-frame-id formula must yield 2 (the counter value),
    # not 1 (which would collide with the popped frame's proc/env naming).
    r = evaluate(
      source: CLOSURE_SRC,
      writes: {
        "CallStack!B6" => 0, "CallStack!C6" => "main",
        "CallStack!D6" => 0, "CallStack!H6" => "✓",
        "CallStack_next_frame_id" => 2,
      },
      locate: {
        fid: { sheet: "irep_main", contains: "CallStack_next_frame_id" },
      },
      values: [:fid],
    )
    assert_equal 2, r[:values]["fid"],
      "new frame_id must come from the monotonic counter (CallStack_next_frame_id), " \
      "not from MAX(live frames)+1 which would reuse the popped frame_id 1"
  end
end
