module Opcodes
  class RangeExc < Opcode
    handles "RANGE_EXC"
    description "Build an exclusive Range from R[a]...R[a+1] (excluding the upper bound) and put it in R[a]."

    def render
      "Build an exclusive Range from the value in #{args[0]} up to (but not including) the value in #{reg_at(args[0], 1)}. Put the Range in #{args[0]}.\t\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
