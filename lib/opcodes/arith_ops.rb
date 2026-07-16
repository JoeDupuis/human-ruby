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
      primitive = if function
                    "#{excel_op}(Editable_R#{di}, #{rhs_expr})"
                  elsif sym == "+"
                    plus_primitive(di, rhs_expr)
                  else
                    "Editable_R#{di} #{excel_op} #{rhs_expr}"
                  end
      set("Set #{dest} to:", "=IFERROR(#{override}, #{primitive})", link: "{{NAV_REG:#{dest}}}")
    end

    # Ruby's `+` adds numbers and concatenates strings; Excel's `+` is
    # arithmetic only, so `"hello " + name` came back #VALUE! and the walk
    # wedged on a step whose value cell could never resolve. Try the numeric
    # add first (VALUE coerces the numeric-looking text a values-only paste
    # leaves behind) and fall back to `&` when either side isn't a number.
    #
    # Same trade-off as the comparisons below: registers hold text, so we
    # can't tell integer 5 from string "5" — `"5" + "5"` yields 10 where Ruby
    # says "55". Accepted; the alternative is a formula that can't add.
    def plus_primitive(dest_idx, rhs_expr)
      lhs = "Editable_R#{dest_idx}"
      "IFERROR(VALUE(#{lhs}) + VALUE(#{rhs_expr}), #{lhs} & #{rhs_expr})"
    end

    # Every comparison (`<`, `>`, `<=`, `>=`, `==`, `!=`) coerces numeric-looking
    # text to real numbers before comparing, via `IFERROR(VALUE(x), x)` on both
    # sides. Excel/Sheets rank every number below every text, and a values-only
    # paste can leave one register a native number and the other text — integer
    # literals in particular paste as text while computed results (`%`, `.length`,
    # arithmetic) come back as numbers. Without coercion:
    #   - order ops: `4 < "2"` evaluates TRUE, so an `i < n` loop never exits;
    #   - equality: `0 = "0"` is FALSE, so `i % 3 == 0` and `n != 5` misfire.
    # `IFERROR(VALUE(x), x)` turns "4" into 4 while leaving genuine non-numeric
    # text as itself, so string comparison still works.
    #
    # Trade-off on equality: two numerically-equal-but-textually-different values
    # (`5 == "5"`, `"5" == "5.0"`) now compare equal, where Ruby's `==` would say
    # false. We accept this small divergence — proper types are a future change;
    # with literals stored as text, `5 == "5"` already returned true before this.
    def compare_line(dest:, rhs_reg:, sym:, excel_op:)
      di = dest.sub(/^R/, "")
      ai = rhs_reg.sub(/^R/, "")
      override = operator_override_expr(di, sym)
      lhs = "IFERROR(VALUE(Editable_R#{di}), Editable_R#{di})"
      rhs = "IFERROR(VALUE(Editable_R#{ai}), Editable_R#{ai})"
      primitive = %{IF(#{lhs} #{excel_op} #{rhs}, "true", "false")}
      set("Set #{dest} to:", "=IFERROR(#{override}, #{primitive})", link: "{{NAV_REG:#{dest}}}")
    end

  end
end
