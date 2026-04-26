module Opcodes
  class Loadsym < Opcode
    handles "LOADSYM"
    description "Set the target register to a symbol from the frame's symbol table."

    def render
      "Set #{args[0]} to the symbol #{args[1]}."
    end
  end
end
