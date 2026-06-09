module Opcodes
  class Setsv < Opcode
    handles "SETSV"
    description "Write the value in the source register into a special variable."

    def render
      [set("Set the special variable #{args[0]} to the value in #{args[1]}.", "")]
    end
  end
end
