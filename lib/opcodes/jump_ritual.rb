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
        # Fixed-size segments: the step fence counts Step_accumulator + the live
        # notes on the active sheet. The note-clear below rewinds the loop by
        # wiping this iteration's notes — which would also erase them from the
        # step count. So FIRST bank this iteration's steps into Step_accumulator,
        # then clear. The bank amount is the row count of the cleared range
        # (steps #{target}–#{cur}): every row ticks a note (skips included), so
        # the count is exact, and an internal forward-jump only undercounts the
        # clear — i.e. banks conservatively (segment ends a touch early, never
        # over budget). A compile-time constant (resolved in Python where the row
        # layout is known) — not COUNTA — because the del/jump rows tick notes
        # INSIDE the cleared range after the clear, so a live COUNTA would pick up
        # stale ticks next turn and over-bank. The bank sits inside the cleared
        # range so its own mark is wiped each turn and it re-fires. The fence
        # itself is gated to opcode boundaries, so the transient over-count
        # between this bank and the clear is never observed. Off → nothing.
        steps << loop_counter_bump_step(target, cur) if segment_steps.positive?
        steps << del("Loop back (backward jump). First clear the notes column for this iteration's steps (#{target}–#{cur}) so the sheet keeps tracking where you are.", link: "{{NOTES_CLEAR:#{target}:#{cur}}}", value: "")
        steps << jump("Jump back to step #{target}.#{tail}", link: "{{STEP_LINK:#{target}}}")
        steps
      elsif target
        [jump("Skip to step #{target}.#{tail}", link: "{{STEP_LINK:#{target}}}")]
      end
    end

    def loop_counter_bump_step(target, cur)
      set("Add this loop turn's steps to the step counter on the right (keeps the segment count monotonic across the loop), then clear the notes below.", "=Step_accumulator + {{NOTES_ROWCOUNT:#{target}:#{cur}}}", link: %{=HYPERLINK("#Step_accumulator", "→ Step counter cell")})
    end
  end
end
