module Opcodes
  class Loadi16 < Opcode
    handles "LOADI16"
    description "Set the target register to an inline 16-bit signed integer literal."

    def render
      "Set #{args[0]} to:\t#{args[1]}\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
