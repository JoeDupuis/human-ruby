require_relative "send_primitives"

module Opcodes
  class Sendb < Opcode
    include SendPrimitives

    handles "SENDB"
    description "Call a method on the value in R[a] with positional/keyword args AND a block (block lives in the register just past the args). The return value replaces R[a]."

    def render
      arity = parse_send_arity(args[2])
      receiver_phrase = "the value in #{args[0]}"
      primitive = primitive_phrase(args[1], dest: args[0], receiver_phrase: receiver_phrase, arity: arity, with_block: true)
      return primitive if primitive

      first = reg_at(args[0], 1)
      "Call #{args[1]} on #{receiver_phrase} with #{positional_arg_phrase(arity, first)}#{keyword_arg_phrase(arity)} and a block from the register just past the args. Replace #{args[0]} with the return value."
    end
  end
end
