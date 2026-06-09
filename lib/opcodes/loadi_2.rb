module Opcodes
  class Loadi2 < Opcode
    handles "LOADI_2"
    description "Set the target register to the integer 2."

    def render
      [set("Set #{args[0]} to:", "2", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
