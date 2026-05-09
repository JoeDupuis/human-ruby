module Opcodes
  class Jmpuw < Opcode
    handles "JMPUW"
    description "Unwind-and-jump: like JMP but also runs any pending ensure-handlers between the current point and the target address."

    def render
      target = step_for_address(args[0])
      if target
        "Skip to step #{target} — but first run any ensure-handlers between here and there.\t{{STEP_LINK:#{target}}}"
      else
        "Continue executing at the instruction at address #{args[0]}, but first run any ensure-handlers between here and there."
      end
    end
  end
end
