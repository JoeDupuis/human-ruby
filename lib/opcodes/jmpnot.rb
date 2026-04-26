module Opcodes
  class Jmpnot < Opcode
    handles "JMPNOT"
    description "Conditional jump: if R[a] is falsy (nil or false), continue at the given byte-address. Otherwise fall through."

    def render
      "If the value in #{args[0]} is falsy (nil or false), continue executing at the instruction at address #{args[1]}. Otherwise continue with the next instruction."
    end
  end
end
