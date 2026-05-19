require_relative "send_primitives"
require_relative "send_ritual"

module Opcodes
  class Ssend0 < Opcode
    include SendPrimitives
    include SendRitual

    handles "SSEND0"
    description "Call a method on `self` (R0) with no arguments. The return value goes into R[a]."

    def render
      arity = [0, 0]
      receiver_phrase = "`self` (R0)"
      primitive = primitive_phrase(args[1], dest: args[0], receiver_phrase: receiver_phrase, arity: arity, receiver_reg: "R0")
      return primitive if primitive

      method_sym = args[1]
      send_ritual(
        receiver_kind: :self,
        dest: args[0],
        method_sym: method_sym,
        arg_phrase: { arity: arity, summary: "no positional args" }
      )
    end
  end
end
