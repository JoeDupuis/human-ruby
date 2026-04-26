module Opcodes
  class Ssendb < Opcode
    handles "SSENDB"
    description "Call a method on `self` (R0) with positional/keyword args AND a block (block lives in the register just past the args)."

    def render
      n = args[2].to_s.sub(/^n=/, "")
      "Call #{args[1]} on `self` (R0), passing #{n} positional arg(s) starting at #{reg_at(args[0], 1)} and a block from the register just past the args. Put the return value in #{args[0]}."
    end
  end
end
