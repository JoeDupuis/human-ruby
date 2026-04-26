module Opcodes
  class Setgv < Opcode
    handles "SETGV"
    description "Write the value in the source register into a global variable."

    def render
      "Set the global variable #{args[0]} to the value in #{args[1]}."
    end
  end
end
