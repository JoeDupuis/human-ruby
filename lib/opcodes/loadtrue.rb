module Opcodes
  class Loadtrue < Opcode
    handles "LOADTRUE"
    description "Set the target register to true."

    def render
      [set("Set #{args[0]} to:", "true", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
