module Opcodes
  class Add < Opcode
    handles "ADD"
    description "Add the value in R[a+1] to the value in R[a], storing the sum back in R[a]."

    def render
      "Add the value in #{reg_at(args[0], 1)} to the value in #{args[0]}. Store the sum in #{args[0]}.\t\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
