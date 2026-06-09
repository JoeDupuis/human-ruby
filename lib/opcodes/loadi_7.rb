module Opcodes
  class Loadi7 < Opcode
    handles "LOADI_7"
    description "Set the target register to the integer 7."

    def render
      [set("Set #{args[0]} to:", "7", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
