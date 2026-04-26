module Opcodes
  class Blkcall < Opcode
    handles "BLKCALL"
    description "Direct block call: invoke the Proc/block held in R[a], passing R[a+1]..R[a+b] as args. The return value replaces R[a]."

    def render
      "Call the block/Proc in #{args[0]}, passing #{args[1]} arg(s) starting at #{reg_at(args[0], 1)}. Replace #{args[0]} with the return value."
    end
  end
end
