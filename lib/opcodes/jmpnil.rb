module Opcodes
  class Jmpnil < Opcode
    handles "JMPNIL"
    description "Conditional jump: if R[a] is exactly nil (false does not match), continue at the given byte-address. Used by safe-navigation `&.`."

    def render
      "If the value in #{args[0]} is exactly nil (false does not count), continue executing at the instruction at address #{args[1]}. Otherwise continue with the next instruction."
    end
  end
end
