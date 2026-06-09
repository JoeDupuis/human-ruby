module Opcodes
  class Ext3 < Opcode
    handles "EXT3"
    description "Prefix marker: widen both the first and second operands of the next instruction to 16 bits."

    def render
      [set("Widen the first and second operands of the next instruction to 16 bits, then execute it.", "")]
    end
  end
end
