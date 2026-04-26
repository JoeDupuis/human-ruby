module Opcodes
  class Break < Opcode
    handles "BREAK"
    description "Inside a block, terminate the enclosing iteration method (e.g. `each`, `times`) and have it return the value in R[a]."

    def render
      "Walk up to the method that yielded into this block. Stop that method's iteration. Hand the value in #{args[0]} back as that method's return value."
    end
  end
end
