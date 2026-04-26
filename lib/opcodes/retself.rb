module Opcodes
  class Retself < Opcode
    handles "RETSELF"
    description "Pop this call frame and return `self` (R0) to the caller."

    def render
      "Stop executing this frame. Hand `self` (R0) back to the caller as the return value."
    end
  end
end
