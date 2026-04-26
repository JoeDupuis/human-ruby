module Opcodes
  class Loadi4 < Opcode
    handles "LOADI_4"
    description "Set the target register to the integer 4."

    def render
      "Set #{args[0]} to 4."
    end
  end
end
