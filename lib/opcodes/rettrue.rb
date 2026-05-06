require_relative "return_ritual"

module Opcodes
  class Rettrue < Opcode
    include ReturnRitual

    handles "RETTRUE"
    description "Pop this call frame and return true to the caller."

    def render
      return_ritual(value_phrase: "true")
    end
  end
end
