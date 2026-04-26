module Opcodes
  class Jmpuw < Opcode
    handles "JMPUW"
    description "Unwind-and-jump: like JMP but also runs any pending ensure-handlers between the current point and the target address."

    def render
      "Continue executing at the instruction at address #{args[0]}, but first run any ensure-handlers between here and there."
    end
  end
end
