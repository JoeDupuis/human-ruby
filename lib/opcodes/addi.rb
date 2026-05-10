module Opcodes
  class Addi < Opcode
    handles "ADDI"
    description "Add an inline integer literal to the value in the target register, storing the sum back in the same register."

    def render
      "Add #{args[1]} to the value in #{args[0]}. Store the sum in #{args[0]}.\t\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
