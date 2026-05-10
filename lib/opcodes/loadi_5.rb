module Opcodes
  class Loadi5 < Opcode
    handles "LOADI_5"
    description "Set the target register to the integer 5."

    def render
      "Set #{args[0]} to:\t5\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
