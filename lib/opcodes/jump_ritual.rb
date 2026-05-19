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
        <<~BODY.strip
          Loop back (backward jump). First clear the notes column for this iteration's steps (#{target}–#{cur}) so the sheet keeps tracking where you are.\t{{NOTES_CLEAR:#{target}:#{cur}}}
          Jump back to step #{target}.#{tail}\t{{STEP_LINK:#{target}}}
        BODY
      elsif target
        "Skip to step #{target}.#{tail}\t{{STEP_LINK:#{target}}}"
      end
    end
  end
end
