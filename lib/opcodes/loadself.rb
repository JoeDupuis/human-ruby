module Opcodes
  class Loadself < Opcode
    handles "LOADSELF"
    description "Set the target register to R0 (the current frame's `self`)."

    def render
      "Set #{args[0]} to:\t=Editable_R0\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
