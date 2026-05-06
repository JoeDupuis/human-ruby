require_relative "return_ritual"

module Opcodes
  class Break < Opcode
    include ReturnRitual

    handles "BREAK"
    description "Inside a block, terminate the enclosing iteration method (e.g. `each`, `times`) and have it return the value in R[a]."

    def render
      return_ritual(value_phrase: "the value in #{args[0]}", kind: :break)
    end
  end
end
