module Opcodes
  class Ssend < Opcode
    handles "SSEND"
    description "Call a method on `self` (R0). Positional args sit in R[a+1]..R[a+n]; keyword pairs follow. The return value goes into R[a]."

    def render
      arity = parse_send_arity(args[2])
      first = reg_at(args[0], 1)
      "Call #{args[1]} on `self` (R0) with #{positional_arg_phrase(arity, first)}#{keyword_arg_phrase(arity)}. Put the return value in #{args[0]}."
    end
  end
end
