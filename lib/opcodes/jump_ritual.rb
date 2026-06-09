module Opcodes
  # Jump rendering shared by JMP/JMPUW. A forward (or unknown) jump is a
  # one-line "skip to step N". A *backward* jump is a loop back-edge: the
  # human re-executes the body, so this iteration's Notes must be cleared
  # first or the active-frame position (LOOKUP of the deepest non-empty
  # Note) stays stuck past the loop. Clearing is scoped to steps
  # target..current — never the whole frame, or the position falls back to
  # frame entry instead of the loop head. Mirrors the _prep (way in) and
  # RETURN (way out) note-clears; this is the way-back one.
  module JumpRitual
    def jump_body(target, suffix: "")
      cur = step_number
      tail = suffix.empty? ? "" : " #{suffix}"
      if target && cur && target < cur
        steps = []
        # Fixed-size segments: a call-free loop (e.g. `while i < n; i += 1; end`,
        # whose body is inline primitives) never advances the frame counter, so
        # the segment fence would never fire and a worker could grind it forever.
        # Bump the counter once per loop turn so the loop counts toward the chunk
        # size. This runs FIRST (the step's header), before the note-clear that
        # rewinds the loop — and it sits inside the NOTES_CLEAR range, so its own
        # mark is wiped each turn and it re-fires. The fence is then evaluated by
        # the back-button when the rewind lands the user at the loop top, a clean
        # resumable boundary (never mid-rewind). Off (segment_frames == 0) emits
        # nothing, so non-segmented workbooks are unchanged.
        steps << loop_counter_bump_step if segment_frames.positive?
        steps << del("Loop back (backward jump). First clear the notes column for this iteration's steps (#{target}–#{cur}) so the sheet keeps tracking where you are.", link: "{{NOTES_CLEAR:#{target}:#{cur}}}", value: "")
        steps << jump("Jump back to step #{target}.#{tail}", link: "{{STEP_LINK:#{target}}}")
        steps
      elsif target
        [jump("Skip to step #{target}.#{tail}", link: "{{STEP_LINK:#{target}}}")]
      end
    end

    def loop_counter_bump_step
      set("Set NextFrameId (the work counter) to the value on the right — this loop turn counts toward the segment size.", "=CallStack_next_frame_id + 1", link: %{=HYPERLINK("#Nav_prep_next_fid", "→ NextFrameId cell")})
    end
  end
end
