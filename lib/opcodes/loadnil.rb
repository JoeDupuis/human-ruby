module Opcodes
  class Loadnil < Opcode
    handles "LOADNIL"
    description "Set the target register to nil."

    def render
      [set("Set #{args[0]} to:", "nil", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
