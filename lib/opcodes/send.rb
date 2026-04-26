module Opcodes
  class Send < Opcode
    handles "SEND"
    description "Call a method on the value in R[a]. Positional args sit in R[a+1]..R[a+n]; keyword pairs follow. The return value replaces R[a]."

    def render
      n = args[2].to_s.sub(/^n=/, "")
      "Call #{args[1]} on the value in #{args[0]}, passing #{n} positional arg(s) starting at #{reg_at(args[0], 1)}. Replace #{args[0]} with the return value."
    end
  end
end
