module Opcodes
  class Loadi5 < Opcode
    handles "LOADI_5"
    description "Set the target register to the integer 5."

    def render
      "Set #{args[0]} to 5."
    end
  end
end
