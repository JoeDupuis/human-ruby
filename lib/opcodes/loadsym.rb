module Opcodes
  class Loadsym < Opcode
    handles "LOADSYM"
    description "Set the target register to a symbol from the frame's symbol table."

    def render
      "Set #{args[0]} to:\t#{args[1]}\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
