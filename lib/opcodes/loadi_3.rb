module Opcodes
  class Loadi3 < Opcode
    handles "LOADI_3"
    description "Set the target register to the integer 3."

    def render
      [set("Set #{args[0]} to:", "3", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
