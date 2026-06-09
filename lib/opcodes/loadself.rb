module Opcodes
  class Loadself < Opcode
    handles "LOADSELF"
    description "Set the target register to R0 (the current frame's `self`)."

    def render
      [set("Set #{args[0]} to:", "=Editable_R0", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
