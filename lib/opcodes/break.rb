require_relative "return_ritual"

module Opcodes
  class Break < Opcode
    include ReturnRitual

    handles "BREAK"
    description "Inside a block, terminate the enclosing iteration method (e.g. `each`, `times`) and have it return the value in R[a]."

    def render
      idx = args[0].sub(/^R/, "")
      return_ritual(return_value: "=Editable_R#{idx}", kind: :break)
    end
  end
end
