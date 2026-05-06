require_relative "send_primitives"

module Opcodes
  class Ssendb < Opcode
    include SendPrimitives

    handles "SSENDB"
    description "Call a method on `self` (R0) with positional/keyword args AND a block (block lives in the register just past the args)."

    def render
      arity = parse_send_arity(args[2])
      receiver_phrase = "`self` (R0)"
      primitive = primitive_phrase(args[1], dest: args[0], receiver_phrase: receiver_phrase, arity: arity, with_block: true)
      return primitive if primitive

      first = reg_at(args[0], 1)
      "Call #{args[1]} on #{receiver_phrase} with #{positional_arg_phrase(arity, first)}#{keyword_arg_phrase(arity)} and a block from the register just past the args. Put the return value in #{args[0]}."
    end
  end
end
