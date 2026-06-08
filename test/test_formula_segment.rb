require_relative "formula_eval/harness"

# Subsystem: fixed-size-segment fence (--segment-frames).
#
# The back-button nav formula leads with a segment branch gated on the
# `Segment_fires` named range:
#
#   Segment_fires := (CallStack_next_frame_id - Segment_base_fid) >= K
#
# When the work odometer has advanced K frames into the current chunk the
# back-button routes the human to the `segment` landing; otherwise it falls
# through to the normal stdin/done/next-step routing. The back-button LABEL is
# the uniform "→ Next step" in every state (only the hyperlink target differs),
# so the fence's effect is observed on the unified Done page TITLE: a tripped
# fence is a terminal state ("You are done!"), while an inert fence leaves the
# in-between resume state (blank title, only the "→ Next step" button). These
# cases evaluate the live formula under LibreOffice recalc. The back-button's
# segment ROUTING (target = Nav_segment) is covered as a formula-structure
# check in test_compiled_formulas.rb.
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
  # Fence fired -> terminal message; fence inert -> in-between resume (blank
  # title, the worker just clicks "→ Next step").
  FENCE_TITLE  = "You are done!".freeze
  RESUME_TITLE = "".freeze

  # Locate the Done page's title cell by the terminal-state branch text, which
  # is unique to that formula (present whatever the live state).
  LOCATE = {
    done_title: { sheet: "Done", contains: "You are done!", nth: 0 },
  }.freeze

  # Odometer advanced 2 frames past the base (2 - 0 >= 2) -> fence fires.
  def test_fence_fires_when_odometer_advances_segment_size_frames
    r = evaluate(
      source: SRC,
      compile_flags: FLAGS,
      writes: { "CallStack_next_frame_id" => 2, "Segment_base_fid" => 0 },
      locate: LOCATE,
      values: [:done_title],
    )
    assert_equal FENCE_TITLE, r[:values]["done_title"],
      "with next_frame_id - base >= K the fence must fire (Done title flips to the terminal message)"
  end

  # Same chunk, only one frame in (1 - 0 < 2) -> inert, normal routing.
  def test_fence_inert_below_segment_size
    r = evaluate(
      source: SRC,
      compile_flags: FLAGS,
      writes: { "CallStack_next_frame_id" => 1, "Segment_base_fid" => 0 },
      locate: LOCATE,
      values: [:done_title],
    )
    assert_equal RESUME_TITLE, r[:values]["done_title"].to_s,
      "below the segment size the fence is inert and the Done title is blank (in-between resume)"
  end

  # A resumed segment advances the base, so the SAME odometer reading no longer
  # fires (5 - 4 < 2) — proves the fence resets per segment.
  def test_fence_inert_after_base_advances_on_resume
    r = evaluate(
      source: SRC,
      compile_flags: FLAGS,
      writes: { "CallStack_next_frame_id" => 5, "Segment_base_fid" => 4 },
      locate: LOCATE,
      values: [:done_title],
    )
    assert_equal RESUME_TITLE, r[:values]["done_title"].to_s,
      "after the host advances Segment_base_fid the fence must re-arm (not fire on stale progress)"
  end
end
