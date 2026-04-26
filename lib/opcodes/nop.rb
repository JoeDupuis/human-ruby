module Opcodes
  class Nop < Opcode
    handles "NOP"
    description "No operation. Skip and move on to the next instruction."

    def render
      "Do nothing. Move to the next instruction."
    end
  end
end
