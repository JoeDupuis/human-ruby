module Opcodes
  class RangeInc < Opcode
    handles "RANGE_INC"
    description "Build an inclusive Range from R[a]..R[a+1] and put it in R[a]."

    def render
      "Build an inclusive Range from the value in #{args[0]} to the value in #{reg_at(args[0], 1)}. Put the Range in #{args[0]}.\t\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
