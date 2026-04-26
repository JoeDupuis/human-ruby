module Opcodes
  class Jmp < Opcode
    handles "JMP"
    description "Unconditional jump: continue execution at the given byte-address within this frame's bytecode."

    def render
      "Continue executing at the instruction at address #{args[0]}."
    end
  end
end
