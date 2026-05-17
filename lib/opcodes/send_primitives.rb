module Opcodes
  module SendPrimitives
    PRIMITIVES = {
      "puts" => :render_puts,
      "print" => :render_print,
      "p" => :render_p,
      "to_s" => :render_to_s,
      "to_i" => :render_to_i,
      "to_f" => :render_to_f,
      "new" => :render_new,
      "length" => :render_length,
      "size" => :render_length,
      "[]" => :render_aref,
      "[]=" => :render_aset,
      "<<" => :render_push,
      "+" => :render_add,
      "-" => :render_sub,
      "*" => :render_mul,
      "/" => :render_div,
      "%" => :render_mod,
      "==" => :render_eq,
      "!=" => :render_neq,
      "<" => :render_lt,
      "<=" => :render_le,
      ">" => :render_gt,
      ">=" => :render_ge
    }.freeze

    ITERATION_PRIMITIVES = {
      "each" => :render_each,
      "map" => :render_map,
      "collect" => :render_map,
      "select" => :render_select,
      "filter" => :render_select,
      "reject" => :render_reject,
      "times" => :render_times,
      "find" => :render_find,
      "detect" => :render_find
    }.freeze

    def primitive_phrase(sym, dest:, receiver_phrase:, arity:, with_block: false)
      key = sym.to_s.sub(/^:/, "")
      table = with_block ? ITERATION_PRIMITIVES : PRIMITIVES
      name = table[key]
      return nil unless name
      __send__(name, dest: dest, receiver_phrase: receiver_phrase, arity: arity)
    end

    private

    # Excel expression for `Editable_R<idx>.to_s`. Ruby's `puts`/`print`
    # call `to_s` on each arg, which for a symbol drops the leading colon
    # (`:foo` → `"foo"`). All other types pass through unchanged.
    def reg_to_s_expr(idx)
      "IF(LEFT(Editable_R#{idx}, 1)=\":\", MID(Editable_R#{idx}, 2, 1000), Editable_R#{idx})"
    end

    def render_puts(dest:, arity:, **)
      n, _ = arity
      case n
      when :splat
        "Append each value from the splatted array in #{reg_at(dest, 1)} to the `stdout` sheet, each on its own row.\t\t{{NAV_STDOUT_NEXT}}\nClear #{dest}.\t\t{{NAV_REG:#{dest}}}"
      when 0
        "Append a blank row to the `stdout` sheet.\t\t{{NAV_STDOUT_NEXT}}\nClear #{dest}.\t\t{{NAV_REG:#{dest}}}"
      when 1
        idx = reg_at(dest, 1).sub(/^R/, "")
        "Append a row to the `stdout` sheet with this value:\t=#{reg_to_s_expr(idx)}\t{{NAV_STDOUT_NEXT}}\nClear #{dest}.\t\t{{NAV_REG:#{dest}}}"
      else
        exprs = (1..n).map { |i| reg_to_s_expr(reg_at(dest, i).sub(/^R/, "")) }.join(", ")
        "Append #{n} rows to the `stdout` sheet (one per value below):\t=TEXTJOIN(CHAR(10), FALSE, #{exprs})\t{{NAV_STDOUT_NEXT}}\nClear #{dest}.\t\t{{NAV_REG:#{dest}}}"
      end
    end

    def render_print(dest:, arity:, **)
      n, _ = arity
      case n
      when :splat
        "Append each value from the splatted array in #{reg_at(dest, 1)} to the `stdout` sheet's last row (no new rows).\t\t{{NAV_STDOUT_NEXT}}\nClear #{dest}.\t\t{{NAV_REG:#{dest}}}"
      when 0
        "Do nothing.\nClear #{dest}.\t\t{{NAV_REG:#{dest}}}"
      when 1
        idx = reg_at(dest, 1).sub(/^R/, "")
        "Append this value to the `stdout` sheet's last row (no new row):\t=#{reg_to_s_expr(idx)}\t{{NAV_STDOUT_NEXT}}\nClear #{dest}.\t\t{{NAV_REG:#{dest}}}"
      else
        exprs = (1..n).map { |i| reg_to_s_expr(reg_at(dest, i).sub(/^R/, "")) }.join(", ")
        "Append the values below (concatenated) to the `stdout` sheet's last row:\t=CONCAT(#{exprs})\t{{NAV_STDOUT_NEXT}}\nClear #{dest}.\t\t{{NAV_REG:#{dest}}}"
      end
    end

    def render_p(dest:, arity:, **)
      n, _ = arity
      case n
      when :splat
        "Append the inspect-form of each value from the splatted array in #{reg_at(dest, 1)} to the `stdout` sheet, each on its own row.\t\t{{NAV_STDOUT_NEXT}}\nPut the splatted array in #{dest}.\t\t{{NAV_REG:#{dest}}}"
      when 0
        "Do nothing.\nClear #{dest}.\t\t{{NAV_REG:#{dest}}}"
      when 1
        idx = reg_at(dest, 1).sub(/^R/, "")
        "Append a row to the `stdout` sheet with the inspect-form of this value:\t=Editable_R#{idx}\t{{NAV_STDOUT_NEXT}}\nSet #{dest} to the same value.\t\t{{NAV_REG:#{dest}}}"
      else
        "Append #{n} rows to the `stdout` sheet (one per value in #{reg_at(dest, 1)}..#{reg_at(dest, n)} as inspect-form).\t\t{{NAV_STDOUT_NEXT}}\nPut those values as an array in #{dest}.\t\t{{NAV_REG:#{dest}}}"
      end
    end

    def render_to_s(dest:, receiver_phrase:, **)
      "Turn #{receiver_phrase} into text. Example: the number `123` becomes the text `\"123\"`. Put the result in #{dest}.\t\t{{NAV_REG:#{dest}}}"
    end

    def render_to_i(dest:, receiver_phrase:, **)
      "Turn #{receiver_phrase} into a whole number. Example: the text `\"42\"` becomes the number `42`. Put the result in #{dest}.\t\t{{NAV_REG:#{dest}}}"
    end

    def render_to_f(dest:, receiver_phrase:, **)
      "Turn #{receiver_phrase} into a decimal number. Example: the text `\"3.14\"` becomes the number `3.14`. Put the result in #{dest}.\t\t{{NAV_REG:#{dest}}}"
    end

    def render_new(dest:, receiver_phrase:, arity:, **)
      a_n = dest.sub(/^R/, "")
      # Class name for the new instance. Pre-step-2 (R[a] = class), the first
      # branch resolves the class's name row directly. Post-step-2 (R[a] =
      # new instance), it falls back to whatever's already in the new heap
      # row's class column — keeping the cell stable on revisit once the
      # user has typed it in.
      class_name_formula = %{=IFERROR(INDEX(ObjectHeap_value, MATCH(Editable_R#{a_n} & "|name", ObjectHeap_lookup_key, 0)), IFERROR(INDEX(ObjectHeap_class, MATCH(Editable_R#{a_n}, ObjectHeap_obj_id, 0)), ""))}
      next_obj_id_formula = %{="obj_" & (1 + MAX(ObjectHeap_obj_id_num))}
      current_max_obj_id_formula = %{="obj_" & MAX(ObjectHeap_obj_id_num)}
      # idem_skip_for_row (lib/spreadsheet_generator.py) finds the col-B
      # "key" cell by a fixed offset from each line's column letter — keep
      # the "In column A/B/C/D, type:" sub-steps strictly consecutive, in
      # column order, or the heap idempotent-skip targets the wrong cell.
      alloc_lines = [
        "1. On the next empty row of ObjectHeap, set the following values:\t\t{{SELECT_VALUES}}\t{{NAV_HEAP_NEXT}}\t#{next_obj_id_formula}\t(role)\tinstance\t#{class_name_formula}",
        "1a. In column A (obj_id), type:\t#{next_obj_id_formula}\t{{NAV_HEAP_NEXT_A}}",
        "1b. In column B (key), type:\t(role)\t{{NAV_HEAP_LAST_B:\"obj_\" & MAX(ObjectHeap_obj_id_num)}}",
        "1c. In column C (value), type:\tinstance\t{{NAV_HEAP_LAST_C:\"obj_\" & MAX(ObjectHeap_obj_id_num)}}",
        "1d. In column D (class), type:\t#{class_name_formula}\t{{NAV_HEAP_LAST_D:\"obj_\" & MAX(ObjectHeap_obj_id_num)}}",
        "2. Set #{dest} to (the obj_id you just appended above):\t#{current_max_obj_id_formula}\t{{NAV_REG:#{dest}}}"
      ]

      send_lines = send_ritual_body(
        receiver_kind: :explicit,
        dest: dest,
        method_sym: ":initialize",
        arg_phrase: { arity: arity, summary: "(constructor args)" },
        start_step: 3
      )

      (alloc_lines + send_lines).join("\n")
    end

    def render_length(dest:, receiver_phrase:, **)
      "Count the items in #{receiver_phrase} (characters for a String, elements for an Array, key/value pairs for a Hash). Put the count in #{dest}.\t\t{{NAV_REG:#{dest}}}"
    end

    def render_aref(dest:, receiver_phrase:, arity:, **)
      n, _ = arity
      case n
      when 1
        "Look up index/key #{reg_at(dest, 1)} in #{receiver_phrase}. Put the value in #{dest}.\t\t{{NAV_REG:#{dest}}}"
      else
        "Look up #{receiver_phrase} using the args in #{reg_at(dest, 1)}..#{reg_at(dest, n)}. Put the value in #{dest}.\t\t{{NAV_REG:#{dest}}}"
      end
    end

    def render_aset(dest:, receiver_phrase:, arity:, **)
      n, _ = arity
      if n == 2
        "In #{receiver_phrase}, set index/key #{reg_at(dest, 1)} to the value in #{reg_at(dest, 2)}. Then put #{reg_at(dest, 2)} in #{dest}."
      else
        "In #{receiver_phrase}, perform an indexed assignment using the args in #{reg_at(dest, 1)}..#{reg_at(dest, n)}. Then put the assigned value in #{dest}."
      end
    end

    def render_push(dest:, receiver_phrase:, arity:, **)
      _, _ = arity
      "Append the value in #{reg_at(dest, 1)} to #{receiver_phrase} (push for Array, concat for String). #{dest} still holds the (now-extended) collection."
    end

    def render_each(dest:, receiver_phrase:, **)
      "For each item in #{receiver_phrase}, run the block with that item. When all items are done, put the original collection back in #{dest}."
    end

    def render_map(dest:, receiver_phrase:, **)
      "For each item in #{receiver_phrase}, run the block with that item. Collect every block result into a new array. Put the new array in #{dest}.\t\t{{NAV_REG:#{dest}}}"
    end

    def render_select(dest:, receiver_phrase:, **)
      "For each item in #{receiver_phrase}, run the block with that item. Keep only the items where the block result is truthy. Put the kept items as a new array in #{dest}.\t\t{{NAV_REG:#{dest}}}"
    end

    def render_reject(dest:, receiver_phrase:, **)
      "For each item in #{receiver_phrase}, run the block with that item. Drop the items where the block result is truthy. Put the remaining items as a new array in #{dest}.\t\t{{NAV_REG:#{dest}}}"
    end

    def render_times(dest:, receiver_phrase:, **)
      "For each whole number from `0` up to (but not including) #{receiver_phrase}, run the block with that number. When done, put the original number back in #{dest}."
    end

    def render_add(dest:, **kwargs); render_arith(dest: dest, sym: "+", excel_op: "+"); end
    def render_sub(dest:, **kwargs); render_arith(dest: dest, sym: "-", excel_op: "-"); end
    def render_mul(dest:, **kwargs); render_arith(dest: dest, sym: "*", excel_op: "*"); end
    def render_div(dest:, **kwargs); render_arith(dest: dest, sym: "/", excel_op: "/"); end
    def render_mod(dest:, **kwargs); render_arith(dest: dest, sym: "%", excel_op: "MOD", function: true); end
    def render_eq(dest:, **kwargs); render_compare(dest: dest, sym: "==", excel_op: "="); end
    def render_neq(dest:, **kwargs); render_compare(dest: dest, sym: "!=", excel_op: "<>"); end
    def render_lt(dest:, **kwargs); render_compare(dest: dest, sym: "<", excel_op: "<"); end
    def render_le(dest:, **kwargs); render_compare(dest: dest, sym: "<=", excel_op: "<="); end
    def render_gt(dest:, **kwargs); render_compare(dest: dest, sym: ">", excel_op: ">"); end
    def render_ge(dest:, **kwargs); render_compare(dest: dest, sym: ">=", excel_op: ">="); end

    def render_arith(dest:, sym:, excel_op:, function: false)
      arg_reg = reg_at(dest, 1)
      di = dest.sub(/^R/, "")
      ai = arg_reg.sub(/^R/, "")
      method_lit = ":#{sym}"
      override = override_lookup(di, method_lit)
      primitive = function ? "#{excel_op}(Editable_R#{di}, Editable_R#{ai})" \
                           : "Editable_R#{di} #{excel_op} Editable_R#{ai}"
      formula = "=IFERROR(#{override}, #{primitive})"
      "Set #{dest} to:\t#{formula}\t{{NAV_REG:#{dest}}}"
    end

    def render_compare(dest:, sym:, excel_op:)
      arg_reg = reg_at(dest, 1)
      di = dest.sub(/^R/, "")
      ai = arg_reg.sub(/^R/, "")
      method_lit = ":#{sym}"
      override = override_lookup(di, method_lit)
      primitive = "IF(Editable_R#{di} #{excel_op} Editable_R#{ai}, \"true\", \"false\")"
      formula = "=IFERROR(#{override}, #{primitive})"
      "Set #{dest} to:\t#{formula}\t{{NAV_REG:#{dest}}}"
    end

    def override_lookup(dest_idx, method_lit)
      key_lit = method_lit.gsub('"', '""')
      "INDEX(ObjectHeap_value, MATCH(Editable_R#{dest_idx} & \"|#{key_lit}\", ObjectHeap_lookup_key, 0))"
    end

    def render_find(dest:, receiver_phrase:, **)
      "For each item in #{receiver_phrase}, run the block with that item. Stop at the first item whose block result is truthy and put that item in #{dest}. If no item matches, put nil in #{dest}."
    end
  end
end
