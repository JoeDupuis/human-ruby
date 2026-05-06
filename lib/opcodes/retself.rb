require_relative "return_ritual"

module Opcodes
  class Retself < Opcode
    include ReturnRitual

    handles "RETSELF"
    description "Pop this call frame and return `self` (R0) to the caller."

    def render
      return_ritual(value_phrase: "`self` (R0 in this frame)")
    end
  end
end
