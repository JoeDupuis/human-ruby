module Opcodes
  class Loadi1 < Opcode
    handles "LOADI_1"
    description "Set the target register to the integer 1."

    def render
      "Set #{args[0]} to:\t1\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
