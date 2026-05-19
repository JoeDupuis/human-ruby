require_relative "send_primitives"
require_relative "send_ritual"

module Opcodes
  class Ssend < Opcode
    include SendPrimitives
    include SendRitual

    handles "SSEND"
    description "Call a method on `self` (R0). Positional args sit in R[a+1]..R[a+n]; keyword pairs follow. The return value goes into R[a]."

    def render
      arity = parse_send_arity(args[2])
      receiver_phrase = "`self` (R0)"
      primitive = primitive_phrase(args[1], dest: args[0], receiver_phrase: receiver_phrase, arity: arity, receiver_reg: "R0")
      return primitive if primitive

      method_sym = args[1]
      first = reg_at(args[0], 1)
      summary = "#{positional_arg_phrase(arity, first)}#{keyword_arg_phrase(arity)}"
      send_ritual(
        receiver_kind: :self,
        dest: args[0],
        method_sym: method_sym,
        arg_phrase: { arity: arity, summary: summary }
      )
    end
  end
end
