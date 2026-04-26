module Opcodes
  class Rettrue < Opcode
    handles "RETTRUE"
    description "Pop this call frame and return true to the caller."

    def render
      "Stop executing this frame. Hand true back to the caller as the return value."
    end
  end
end
