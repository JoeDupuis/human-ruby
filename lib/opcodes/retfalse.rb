require_relative "return_ritual"

module Opcodes
  class Retfalse < Opcode
    include ReturnRitual

    handles "RETFALSE"
    description "Pop this call frame and return false to the caller."

    def render
      return_ritual(value_phrase: "false")
    end
  end
end
