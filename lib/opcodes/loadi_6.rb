module Opcodes
  class Loadi6 < Opcode
    handles "LOADI_6"
    description "Set the target register to the integer 6."

    def render
      [set("Set #{args[0]} to:", "6", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
