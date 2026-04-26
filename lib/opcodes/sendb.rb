module Opcodes
  class Sendb < Opcode
    handles "SENDB"
    description "Call a method on the value in R[a] with positional/keyword args AND a block (block lives in the register just past the args). The return value replaces R[a]."

    def render
      n = args[2].to_s.sub(/^n=/, "")
      "Call #{args[1]} on the value in #{args[0]}, passing #{n} positional arg(s) starting at #{reg_at(args[0], 1)} and a block from the register just past the args. Replace #{args[0]} with the return value."
    end
  end
end
