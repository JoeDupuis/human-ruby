module Opcodes
  class Mul < Opcode
    handles "MUL"
    description "Multiply the value in R[a] by the value in R[a+1], storing the product back in R[a]."

    def render
      "Multiply the value in #{args[0]} by the value in #{reg_at(args[0], 1)}. Store the product in #{args[0]}.\t\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
