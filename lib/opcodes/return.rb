require_relative "return_ritual"

module Opcodes
  class Return < Opcode
    include ReturnRitual

    handles "RETURN"
    description "Pop this call frame and return the value in R[a] to the caller. The caller resumes from where it called this method."

    def render
      return_ritual(value_phrase: "the value in #{args[0]}")
    end
  end
end
