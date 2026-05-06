require_relative "return_ritual"

module Opcodes
  class Retnil < Opcode
    include ReturnRitual

    handles "RETNIL"
    description "Pop this call frame and return nil to the caller."

    def render
      return_ritual(value_phrase: "nil")
    end
  end
end
