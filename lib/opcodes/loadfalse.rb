module Opcodes
  class Loadfalse < Opcode
    handles "LOADFALSE"
    description "Set the target register to false."

    def render
      [set("Set #{args[0]} to:", "false", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
