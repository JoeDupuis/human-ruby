module Opcodes
  class Loadtrue < Opcode
    handles "LOADTRUE"
    description "Set the target register to true."

    def render
      "Set #{args[0]} to:\ttrue"
    end
  end
end
