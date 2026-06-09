require_relative "arith_ops"

module Opcodes
  class Sub < Opcode
    include ArithOps

    handles "SUB"
    description "Subtract the value in R[a+1] from the value in R[a], storing the difference back in R[a]."

    def render
      rhs = reg_at(args[0], 1).sub(/^R/, "")
      [arith_line(dest: args[0], rhs_expr: "Editable_R#{rhs}", sym: "-", excel_op: "-")]
    end
  end
end
