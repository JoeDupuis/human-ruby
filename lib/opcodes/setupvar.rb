module Opcodes
  class Setupvar < Opcode
    handles "SETUPVAR"
    description "Write the value in the source register into a local in an enclosing frame. `b` is the slot index in the outer frame's locals; `c` is how many lexical frames up to walk."

    def render
      "Walk #{args[2]} frame(s) up the lexical chain (0 means the immediate parent block/method). Set slot #{args[1]} in that frame's local variables to the value in #{args[0]}."
    end
  end
end
