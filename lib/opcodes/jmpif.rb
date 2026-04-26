module Opcodes
  class Jmpif < Opcode
    handles "JMPIF"
    description "Conditional jump: if R[a] is truthy (anything other than nil/false), continue at the given byte-address. Otherwise fall through."

    def render
      "If the value in #{args[0]} is truthy (not nil, not false), continue executing at the instruction at address #{args[1]}. Otherwise continue with the next instruction."
    end
  end
end
