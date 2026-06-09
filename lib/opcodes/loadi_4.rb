module Opcodes
  class Loadi4 < Opcode
    handles "LOADI_4"
    description "Set the target register to the integer 4."

    def render
      [set("Set #{args[0]} to:", "4", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
