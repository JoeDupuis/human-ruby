require_relative "formula_eval/harness"

# Subsystem: step-granular segment fence (--segment-steps, step-based).
#
# Replaces the old frame-counter fence. The back-button's segment branch is
# gated on the `Segment_fires` named range, now:
#
#   Segment_fires := AND(
#     (Step_accumulator + Live_notes - Step_base) >= K,   # step odometer
#     <back-button landing row is an opcode boundary>)     # never mid-clear
#
# Total executed steps = Step_accumulator (banked across note-clears) + the live
# (un-cleared) notes on the active sheet. These cases drive the arithmetic via
# the named cells with no notes ticked: the landing then resolves to the frame
# *entry* row (an opcode boundary), so the gate is satisfied and we isolate the
# odometer/rebase behavior. The mid-clear gate (suppression on a sub-step row)
# is exercised by the loop/return bank-step cases.
#
# Observed on the unified Done page TITLE: a tripped fence is the terminal state
# ("You are done!" — a plain dead-end the worker just leaves); an inert fence
# leaves the in-between resume state (blank title, only the "→ Next step" button).
class TestFormulaStepFence < FormulaEvalTest
  SRC = <<~RUBY.freeze
    a = 1
    b = 2
    c = 3
    d = 4
    e = 5
    puts a + b + c + d + e
  RUBY

  FLAGS = ["--segment-steps", "3"].freeze
  FENCE_TITLE  = "You are done!".freeze
  RESUME_TITLE = "".freeze

  LOCATE = {
    done_title: { sheet: "Done", contains: "You are done!", nth: 0 },
  }.freeze

  # Odometer advanced K steps past the base (3 - 0 >= 3) at a clean boundary
  # (no notes -> landing is the frame-entry header) -> fence fires.
  def test_fence_fires_when_step_odometer_advances_segment_size
    r = evaluate(
      source: SRC,
      compile_flags: FLAGS,
      writes: { "Step_accumulator" => 3, "Step_base" => 0 },
      locate: LOCATE,
      values: [:done_title],
    )
    assert_equal FENCE_TITLE, r[:values]["done_title"],
      "with Step_accumulator + Live_notes - Step_base >= K the fence must fire"
  end

  # Same chunk, only two steps in (2 - 0 < 3) -> inert, normal routing.
  def test_fence_inert_below_segment_size
    r = evaluate(
      source: SRC,
      compile_flags: FLAGS,
      writes: { "Step_accumulator" => 2, "Step_base" => 0 },
      locate: LOCATE,
      values: [:done_title],
    )
    assert_equal RESUME_TITLE, r[:values]["done_title"].to_s,
      "below the segment size the fence is inert (Done title blank, in-between resume)"
  end

  # A resumed segment advances Step_base, so the SAME odometer reading no longer
  # fires (5 - 4 < 3) — proves the fence re-arms per segment off the step count.
  def test_fence_inert_after_step_base_advances_on_resume
    r = evaluate(
      source: SRC,
      compile_flags: FLAGS,
      writes: { "Step_accumulator" => 5, "Step_base" => 4 },
      locate: LOCATE,
      values: [:done_title],
    )
    assert_equal RESUME_TITLE, r[:values]["done_title"].to_s,
      "after the host advances Step_base the fence must re-arm (not fire on stale progress)"
  end
end
