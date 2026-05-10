module Opcodes
  class Move < Opcode
    handles "MOVE"
    description "Copy the value from the source register into the target register. Both registers retain their values."

    def render
      src_reg = args[1].sub(/^R/, "")
      "Copy the value from #{args[1]} into #{args[0]}:\t=Editable_R#{src_reg}\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
