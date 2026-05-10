module Opcodes
  class Loadi32 < Opcode
    handles "LOADI32"
    description "Set the target register to an inline 32-bit signed integer literal."

    def render
      "Set #{args[0]} to:\t#{args[1]}\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
