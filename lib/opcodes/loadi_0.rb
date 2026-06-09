module Opcodes
  class Loadi0 < Opcode
    handles "LOADI_0"
    description "Set the target register to the integer 0."

    def render
      [set("Set #{args[0]} to:", "0", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
