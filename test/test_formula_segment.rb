require_relative "formula_eval/harness"

# Subsystem: fixed-size-segment fence (--segment-frames).
#
# The back-button nav formula leads with a segment branch gated on the
# `Segment_fires` named range:
#
#   Segment_fires := (CallStack_next_frame_id - Segment_base_fid) >= K
#
# When the work odometer has advanced K frames into the current chunk the
# back-button routes the human to the `segment` landing ("paste the sentinel
# & submit"); otherwise it falls through to the normal stdin/done/next-step
# routing. These cases evaluate the live formula under LibreOffice recalc.
class TestFormulaSegment < FormulaEvalTest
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

  FLAGS = ["--segment-frames", "2"].freeze
  SEGMENT_MSG = "✋ This part is done — click for what to do next".freeze
  NEXT_MSG = "↩ back to next step in active frame".freeze

  LOCATE = {
    back_link: { sheet: "irep_factorial", contains: "Segment_fires", nth: 0 },
  }.freeze

  # Odometer advanced 2 frames past the base (2 - 0 >= 2) -> fence fires.
  def test_fence_fires_when_odometer_advances_segment_size_frames
    r = evaluate(
      source: SRC,
      compile_flags: FLAGS,
      writes: { "CallStack_next_frame_id" => 2, "Segment_base_fid" => 0 },
      locate: LOCATE,
      values: [:back_link],
    )
    assert_equal SEGMENT_MSG, r[:values]["back_link"],
      "with next_frame_id - base >= K the back-button must route to the segment landing"
  end

  # Same chunk, only one frame in (1 - 0 < 2) -> inert, normal routing.
  def test_fence_inert_below_segment_size
    r = evaluate(
      source: SRC,
      compile_flags: FLAGS,
      writes: { "CallStack_next_frame_id" => 1, "Segment_base_fid" => 0 },
      locate: LOCATE,
      values: [:back_link],
    )
    assert_equal NEXT_MSG, r[:values]["back_link"],
      "below the segment size the fence is inert and the back-button shows the normal next-step text"
  end

  # A resumed segment advances the base, so the SAME odometer reading no longer
  # fires (5 - 4 < 2) — proves the fence resets per segment.
  def test_fence_inert_after_base_advances_on_resume
    r = evaluate(
      source: SRC,
      compile_flags: FLAGS,
      writes: { "CallStack_next_frame_id" => 5, "Segment_base_fid" => 4 },
      locate: LOCATE,
      values: [:back_link],
    )
    assert_equal NEXT_MSG, r[:values]["back_link"],
      "after the host advances Segment_base_fid the fence must re-arm (not fire on stale progress)"
  end
end
