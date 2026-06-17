module Opcodes
  # Shared formula builders for the arithmetic / comparison opcodes and
  # their method-call twins (SEND :+, :==, ...). mruby's OP_MATH tries the
  # fast numeric path and otherwise dispatches to the operator method, so
  # every result is `=IFERROR(<operator override on the heap>, <numeric/
  # text primitive>)`. The value lands in the register's value cell — the
  # human copies a computed result, never does mental arithmetic.
  module ArithOps
    def operator_override_expr(dest_idx, sym)
      key = ":#{sym}".gsub('"', '""')
      %{INDEX(ObjectHeap_value, MATCH(Editable_R#{dest_idx} & "|#{key}", ObjectHeap_lookup_key, 0))}
    end

    # rhs_expr is an Excel expression for the right operand: a register
    # (`Editable_R5`) for ADD/SUB/..., or an inline literal for ADDI/SUBI.
    # Returns a single blue `set` Substep — the destination register holds the
    # computed result, so the generator's idem detection flips it to purple
    # when R[dest] already holds that value.
    def arith_line(dest:, rhs_expr:, sym:, excel_op:, function: false)
      di = dest.sub(/^R/, "")
      override = operator_override_expr(di, sym)
      primitive = function ? "#{excel_op}(Editable_R#{di}, #{rhs_expr})" \
                           : "Editable_R#{di} #{excel_op} #{rhs_expr}"
      set("Set #{dest} to:", "=IFERROR(#{override}, #{primitive})", link: "{{NAV_REG:#{dest}}}")
    end

    # Order comparisons (`<`, `>`, `<=`, `>=`) must coerce numeric-looking text
    # to real numbers before comparing. Excel/Sheets rank every number below
    # every text, so a values-only paste that leaves one register a native
    # number and the other text makes e.g. `4 < "2"` evaluate TRUE — an
    # `i < n` loop then never exits and the counter runs away. `IFERROR(VALUE
    # (x), x)` turns "4" into 4 while leaving genuine text as itself, so string
    # ordering (String includes Comparable) still works. Equality (`=`) is left
    # untouched: `"4" = 4` is correctly FALSE and matches Ruby's `"4" == 4`.
    ORDER_OPS = ["<", ">", "<=", ">="].freeze

    def compare_line(dest:, rhs_reg:, sym:, excel_op:)
      di = dest.sub(/^R/, "")
      ai = rhs_reg.sub(/^R/, "")
      override = operator_override_expr(di, sym)
      lhs = "Editable_R#{di}"
      rhs = "Editable_R#{ai}"
      if ORDER_OPS.include?(excel_op)
        lhs = "IFERROR(VALUE(#{lhs}), #{lhs})"
        rhs = "IFERROR(VALUE(#{rhs}), #{rhs})"
      end
      primitive = %{IF(#{lhs} #{excel_op} #{rhs}, "true", "false")}
      set("Set #{dest} to:", "=IFERROR(#{override}, #{primitive})", link: "{{NAV_REG:#{dest}}}")
    end

  end
end
