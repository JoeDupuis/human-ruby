module Opcodes
  class Send0 < Opcode
    handles "SEND0"
    description "Call a method on the value in R[a] with no arguments. The return value replaces R[a]."

    def render
      "Call #{args[1]} on the value in #{args[0]} with no arguments. Replace #{args[0]} with the return value."
    end
  end
end
