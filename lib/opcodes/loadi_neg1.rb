module Opcodes
  class LoadiNeg1 < Opcode
    handles "LOADI__1"
    description "Set the target register to the integer -1."

    def render
      [set("Set #{args[0]} to:", "-1", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
