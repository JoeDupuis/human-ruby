module Opcodes
  class Sub < Opcode
    handles "SUB"
    description "Subtract the value in R[a+1] from the value in R[a], storing the difference back in R[a]."

    def render
      "Subtract the value in #{reg_at(args[0], 1)} from the value in #{args[0]}. Store the difference in #{args[0]}.\t\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
