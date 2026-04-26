module Opcodes
  class Sendb < Opcode
    handles "SENDB"
    description "Call a method on the value in R[a] with positional/keyword args AND a block (block lives in the register just past the args). The return value replaces R[a]."

    def render
      arity = parse_send_arity(args[2])
      first = reg_at(args[0], 1)
      "Call #{args[1]} on the value in #{args[0]} with #{positional_arg_phrase(arity, first)}#{keyword_arg_phrase(arity)} and a block from the register just past the args. Replace #{args[0]} with the return value."
    end
  end
end
