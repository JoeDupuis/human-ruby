module Opcodes
  class Call < Opcode
    handles "CALL"
    description "Tail-call: invoke `self` as a callable (used inside Proc/Method bodies). Overlays the current call frame instead of pushing a new one."

    def render
      [set("Tail-call into `self` (R0). Reuse this same frame — do not push a new one. Pass any args, splats, kwargs, and block already in place.", "")]
    end
  end
end
