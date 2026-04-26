module Opcodes
  class Keyend < Opcode
    handles "KEYEND"
    description "Sanity-check at end of keyword-args handling: raise ArgumentError if the keyword-args dict still has entries (i.e. the caller passed an unknown keyword)."

    def render
      "If the keyword-args dict for this frame is not empty, raise ArgumentError (caller passed an unknown keyword). Otherwise do nothing."
    end
  end
end
