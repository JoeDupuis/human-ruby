require_relative "arith_ops"

module Opcodes
  class Ge < Opcode
    include ArithOps

    handles "GE"
    description "Compare R[a] >= R[a+1]. Replace R[a] with true or false."

    def render
      [compare_line(dest: args[0], rhs_reg: reg_at(args[0], 1), sym: ">=", excel_op: ">=")]
    end
  end
end
