require_relative "send_primitives"
require_relative "send_ritual"

module Opcodes
  class Ssendb < Opcode
    include SendPrimitives
    include SendRitual

    handles "SSENDB"
    description "Call a method on `self` (R0) with positional/keyword args AND a block (block lives in the register just past the args)."

    def render
      arity = parse_send_arity(args[2])
      receiver_phrase = "`self` (R0)"
      primitive = primitive_phrase(args[1], dest: args[0], receiver_phrase: receiver_phrase, arity: arity, receiver_reg: "R0", with_block: true)
      return primitive if primitive

      method_sym = args[1]
      first = reg_at(args[0], 1)
      summary = "#{positional_arg_phrase(arity, first)}#{keyword_arg_phrase(arity)}"
      send_ritual(
        receiver_kind: :self,
        dest: args[0],
        method_sym: method_sym,
        arg_phrase: { arity: arity, summary: summary },
        with_block: true
      )
    end
  end
end
