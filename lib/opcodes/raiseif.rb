module Opcodes
  class Raiseif < Opcode
    handles "RAISEIF"
    description "If the value in R[a] is an exception, raise it (used at the end of an ensure block to re-raise a pending exception). If it's nil, do nothing."

    def render
      [skip("If the value in #{args[0]} is an exception, raise it (resuming exception propagation). If it's nil, do nothing.")]
    end
  end
end
