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

  # CallStack data columns (first_data_row = 8):
  #   B frame_id | C irep | D base | E parked | F proc_id | G return_into |
  #   H ready
  # A simulated mid-recursion stack: main(ready) -> factorial#2(ready)
  # -> factorial#3 half-pushed (NOT ready, deeper frame_id).
  STACK = {
    "CallStack!B8" => 1, "CallStack!C8" => "main",      "CallStack!D8" => 0,  "CallStack!H8" => "✓",
    "CallStack!B9" => 2, "CallStack!C9" => "factorial", "CallStack!D9" => 16, "CallStack!H9" => "✓",
    "CallStack!B10" => 3, "CallStack!C10" => "factorial", "CallStack!D10" => 48, # H8 blank => NOT ready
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

  # The increment used to live as the last step of every SEND/EXEC ritual,
  # but step 7 of the same ritual already made the new frame active, so the
  # back-to-active-frame link rerouted the user through _prep before they
  # reached the increment. The increment now lives in _prep itself — gated
  # between "clear notes" and "set ready" so it can't be skipped.
  PREP_INCREMENT_SRC = "def foo; end\nfoo\nfoo\n".freeze

  def test_prep_advance_target_is_max_plus_one_when_counter_lags
    # Simulate the moment right after a SEND just appended frame_id=3 and
    # cleared parked_at_step (making it active). The NextFrameId counter
    # still holds 3 — the ritual no longer advances it. _prep's job:
    # compute MAX+1 = 4.
    r = evaluate(
      source: PREP_INCREMENT_SRC,
      writes: {
        "CallStack!B8" => 0, "CallStack!C8" => "main",
        "CallStack!D8" => 0, "CallStack!H8" => "✓",
        "CallStack!B9" => 3, "CallStack!C9" => "foo",
        "CallStack!D9" => 8,  # H7 blank => NOT ready
        "CallStack_next_frame_id" => 3,
      },
      locate: {
        target: { sheet: "_prep", contains: "MAX(CallStack_frame_id) + 1", nth: 1 },
      },
      values: [:target],
    )
    assert_equal 4, r[:values]["target"],
      "_prep increment-target formula must evaluate to MAX(live frame_ids) + 1"
  end

  def test_prep_advance_is_skipped_when_counter_already_ahead
    # If a previous _prep visit already advanced the counter past the active frame,
    # the increment row collapses to "" (skip). Otherwise the user would be
    # told to re-paste the same value, which is noise.
    r = evaluate(
      source: PREP_INCREMENT_SRC,
      writes: {
        "CallStack!B8" => 0, "CallStack!C8" => "main",
        "CallStack!D8" => 0, "CallStack!H8" => "✓",
        "CallStack!B9" => 3, "CallStack!C9" => "foo",
        "CallStack!D9" => 8,
        "CallStack_next_frame_id" => 4,  # already advanced
      },
      locate: {
        target: { sheet: "_prep", contains: "MAX(CallStack_frame_id) + 1", nth: 1 },
      },
      values: [:target],
    )
    # openpyxl reads an empty-string formula result back as nil; either is
    # an acceptable "the row collapsed to blank" signal.
    got = r[:values]["target"]
    assert(got == "" || got.nil?,
      "_prep increment-target must collapse to blank when counter is already " \
      "past the active frame, got #{got.inspect}")
  end

  def test_new_frame_id_is_monotonic_does_not_reuse_popped_id
    # Seed: only main is live. A previous call already consumed frame_id 1
    # (popped, gone from CallStack), so the counter has advanced to 2.
    # The next SEND's new-frame-id formula must yield 2 (the counter value),
    # not 1 (which would collide with the popped frame's proc/env naming).
    r = evaluate(
      source: CLOSURE_SRC,
      writes: {
        "CallStack!B8" => 0, "CallStack!C8" => "main",
        "CallStack!D8" => 0, "CallStack!H8" => "✓",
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
