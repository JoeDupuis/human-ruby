module Opcodes
  class Jmp < Opcode
    handles "JMP"
    description "Unconditional jump: continue execution at the given byte-address within this frame's bytecode."

    def render
      target = step_for_address(args[0])
      if target
        "Skip to step #{target}.\t{{STEP_LINK:#{target}}}"
      else
        "Continue executing at the instruction at address #{args[0]}."
      end
    end
  end
end
