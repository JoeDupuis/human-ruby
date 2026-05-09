module Opcodes
  class Loadineg < Opcode
    handles "LOADINEG"
    description "Set the target register to the negation of an inline 8-bit integer literal."

    def render
      "Set #{args[0]} to:\t-#{args[1]}"
    end
  end
end
