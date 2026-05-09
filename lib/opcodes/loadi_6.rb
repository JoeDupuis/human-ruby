module Opcodes
  class Loadi6 < Opcode
    handles "LOADI_6"
    description "Set the target register to the integer 6."

    def render
      "Set #{args[0]} to:\t6"
    end
  end
end
