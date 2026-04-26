module Opcodes
  class ReturnBlk < Opcode
    handles "RETURN_BLK"
    description "Non-local return: from inside a block, return the value in R[a] from the enclosing method (not just from the block). Pops frames until reaching the method's frame, then returns from that frame."

    def render
      "Walk up the frame stack to the enclosing method's frame. Stop executing all frames in between, including this one. Hand the value in #{args[0]} back to that method's caller."
    end
  end
end
