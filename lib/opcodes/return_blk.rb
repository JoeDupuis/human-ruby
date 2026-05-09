require_relative "return_ritual"

module Opcodes
  class ReturnBlk < Opcode
    include ReturnRitual

    handles "RETURN_BLK"
    description "Non-local return: from inside a block, return the value in R[a] from the enclosing method (not just from the block). Pops frames until reaching the method's frame, then returns from that frame."

    def render
      idx = args[0].sub(/^R/, "")
      return_ritual(return_value: "=Editable_R#{idx}", kind: :return_blk)
    end
  end
end
