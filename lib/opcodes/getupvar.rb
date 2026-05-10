module Opcodes
  class Getupvar < Opcode
    handles "GETUPVAR"
    description "Read a local variable from an enclosing frame (used by blocks to access vars from their defining scope). `b` is the slot index in the outer frame's locals; `c` is how many lexical frames up to walk (0 = immediate parent)."

    def render
      "Walk #{args[2]} frame(s) up the lexical chain (0 means the immediate parent block/method). Read slot #{args[1]} from that frame's local variables. Copy its value into #{args[0]}.\t\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
