module Opcodes
  class Loadfalse < Opcode
    handles "LOADFALSE"
    description "Set the target register to false."

    def render
      "Set #{args[0]} to:\tfalse"
    end
  end
end
