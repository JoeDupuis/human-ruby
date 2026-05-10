module Opcodes
  class Ge < Opcode
    handles "GE"
    description "Compare R[a] >= R[a+1]. Replace R[a] with true or false."

    def render
      "Compare the value in #{args[0]} to the value in #{reg_at(args[0], 1)}. Set #{args[0]} to true if #{args[0]} is greater than or equal to #{reg_at(args[0], 1)}, false otherwise.\t\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
