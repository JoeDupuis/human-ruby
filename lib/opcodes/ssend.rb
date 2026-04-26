module Opcodes
  class Ssend < Opcode
    handles "SSEND"
    description "Call a method on `self` (R0). Positional args sit in R[a+1]..R[a+n]; keyword pairs follow. The return value goes into R[a]."

    def render
      n = args[2].to_s.sub(/^n=/, "")
      "Call #{args[1]} on `self` (R0), passing #{n} positional arg(s) starting at #{reg_at(args[0], 1)}. Put the return value in #{args[0]}."
    end
  end
end
