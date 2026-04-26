module Opcodes
  class Ssendb < Opcode
    handles "SSENDB"
    description "Call a method on `self` (R0) with positional/keyword args AND a block (block lives in the register just past the args)."

    def render
      arity = parse_send_arity(args[2])
      first = reg_at(args[0], 1)
      "Call #{args[1]} on `self` (R0) with #{positional_arg_phrase(arity, first)}#{keyword_arg_phrase(arity)} and a block from the register just past the args. Put the return value in #{args[0]}."
    end
  end
end
