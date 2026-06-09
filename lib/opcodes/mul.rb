require_relative "arith_ops"

module Opcodes
  class Mul < Opcode
    include ArithOps

    handles "MUL"
    description "Multiply the value in R[a] by the value in R[a+1], storing the product back in R[a]."

    def render
      rhs = reg_at(args[0], 1).sub(/^R/, "")
      [arith_line(dest: args[0], rhs_expr: "Editable_R#{rhs}", sym: "*", excel_op: "*")]
    end
  end
end
