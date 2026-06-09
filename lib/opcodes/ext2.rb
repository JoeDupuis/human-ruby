module Opcodes
  class Ext2 < Opcode
    handles "EXT2"
    description "Prefix marker: widen the second operand of the next instruction to 16 bits."

    def render
      [set("Widen the second operand of the next instruction to 16 bits, then execute it.", "")]
    end
  end
end
