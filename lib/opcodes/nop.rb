module Opcodes
  class Nop < Opcode
    handles "NOP"
    description "No operation. Skip and move on to the next instruction."

    def render
      [skip("No operation — nothing to do here. Continue with the next instruction.")]
    end
  end
end
