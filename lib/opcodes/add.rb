require_relative "arith_ops"

module Opcodes
  class Add < Opcode
    include ArithOps

    handles "ADD"
    description "Add the value in R[a+1] to the value in R[a], storing the sum back in R[a]."

    def render
      rhs = reg_at(args[0], 1).sub(/^R/, "")
      [arith_line(dest: args[0], rhs_expr: "Editable_R#{rhs}", sym: "+", excel_op: "+")]
    end
  end
end
