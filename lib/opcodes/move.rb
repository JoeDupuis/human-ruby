module Opcodes
  class Move < Opcode
    handles "MOVE"
    description "Set the target register to the value from the source register. Both registers retain their values."

    def render
      src_reg = args[1].sub(/^R/, "")
      [set("Set #{args[0]} to:", "=Editable_R#{src_reg}", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
