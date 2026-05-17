module Opcodes
  class Div < Opcode
    handles "DIV"
    description "Divide the value in R[a] by the value in R[a+1], storing the quotient back in R[a]."

    def render
      "Divide the value in #{args[0]} by the value in #{reg_at(args[0], 1)}. Set #{args[0]} to the quotient.\t\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
