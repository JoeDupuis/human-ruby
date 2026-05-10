module Opcodes
  class LoadiNeg1 < Opcode
    handles "LOADI__1"
    description "Set the target register to the integer -1."

    def render
      "Set #{args[0]} to:\t-1\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
