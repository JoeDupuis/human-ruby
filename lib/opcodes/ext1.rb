module Opcodes
  class Ext1 < Opcode
    handles "EXT1"
    description "Prefix marker: widen the first operand of the next instruction to 16 bits (used when an opcode would otherwise overflow its 8-bit operand)."

    def render
      [set("Widen the first operand of the next instruction to 16 bits, then execute it.", "")]
    end
  end
end
