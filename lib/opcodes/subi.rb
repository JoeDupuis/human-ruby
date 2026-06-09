require_relative "arith_ops"

module Opcodes
  class Subi < Opcode
    include ArithOps

    handles "SUBI"
    description "Subtract an inline integer literal from the value in the target register, storing the difference back in the same register."

    def render
      [arith_line(dest: args[0], rhs_expr: args[1].to_s, sym: "-", excel_op: "-")]
    end
  end
end
