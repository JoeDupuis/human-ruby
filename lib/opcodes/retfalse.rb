module Opcodes
  class Retfalse < Opcode
    handles "RETFALSE"
    description "Pop this call frame and return false to the caller."

    def render
      "Stop executing this frame. Hand false back to the caller as the return value."
    end
  end
end
