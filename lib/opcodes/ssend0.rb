module Opcodes
  class Ssend0 < Opcode
    handles "SSEND0"
    description "Call a method on `self` (R0) with no arguments. The return value goes into R[a]."

    def render
      "Call #{args[1]} on `self` (R0) with no arguments. Put the return value in #{args[0]}."
    end
  end
end
