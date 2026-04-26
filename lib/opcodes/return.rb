module Opcodes
  class Return < Opcode
    handles "RETURN"
    description "Pop this call frame and return the value in R[a] to the caller. The caller resumes from where it called this method."

    def render
      "Stop executing this frame. Hand the value in #{args[0]} back to the caller as the return value."
    end
  end
end
