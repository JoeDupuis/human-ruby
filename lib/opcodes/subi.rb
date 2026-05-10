module Opcodes
  class Subi < Opcode
    handles "SUBI"
    description "Subtract an inline integer literal from the value in the target register, storing the difference back in the same register."

    def render
      "Subtract #{args[1]} from the value in #{args[0]}. Store the difference in #{args[0]}.\t\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
