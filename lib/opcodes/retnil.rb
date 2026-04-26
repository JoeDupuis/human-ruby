module Opcodes
  class Retnil < Opcode
    handles "RETNIL"
    description "Pop this call frame and return nil to the caller."

    def render
      "Stop executing this frame. Hand nil back to the caller as the return value."
    end
  end
end
