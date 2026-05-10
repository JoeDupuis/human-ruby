module Opcodes
  class Loadi0 < Opcode
    handles "LOADI_0"
    description "Set the target register to the integer 0."

    def render
      "Set #{args[0]} to:\t0\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
