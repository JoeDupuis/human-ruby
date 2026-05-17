module Opcodes
  class Move < Opcode
    handles "MOVE"
    description "Set the target register to the value from the source register. Both registers retain their values."

    def render
      src_reg = args[1].sub(/^R/, "")
      "Set #{args[0]} to:\t=Editable_R#{src_reg}\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
