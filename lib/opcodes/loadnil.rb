module Opcodes
  class Loadnil < Opcode
    handles "LOADNIL"
    description "Set the target register to nil."

    def render
      "Set #{args[0]} to:\tnil\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
