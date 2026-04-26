module Opcodes
  class Loadnil < Opcode
    handles "LOADNIL"
    description "Set the target register to nil."

    def render
      "Set #{args[0]} to nil."
    end
  end
end
