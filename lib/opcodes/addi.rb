require_relative "arith_ops"

module Opcodes
  class Addi < Opcode
    include ArithOps

    handles "ADDI"
    description "Add an inline integer literal to the value in the target register, storing the sum back in the same register."

    def render
      [arith_line(dest: args[0], rhs_expr: args[1].to_s, sym: "+", excel_op: "+")]
    end
  end
end
