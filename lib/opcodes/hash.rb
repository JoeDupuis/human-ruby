module Opcodes
  class Hash < Opcode
    handles "HASH"
    description "Build a Hash from `b` key/value pairs starting at R[a]: R[a]=k1, R[a+1]=v1, R[a+2]=k2, R[a+3]=v2, ... The hash is stored in R[a]."

    def render
      n = args[1].to_i
      dest = args[0]
      a = dest.sub(/^R/, "").to_i
      step = step_number

      if step.nil?
        return "Build an empty Hash. Set #{dest} to that empty Hash.\t\t{{NAV_REG:#{dest}}}" if n.zero?
        last = reg_at(dest, n * 2 - 1)
        return "Build a Hash with #{n} pair(s) read from #{dest} through #{last} (alternating key, value). Set #{dest} to that Hash.\t\t{{NAV_REG:#{dest}}}"
      end

      obj_id_expr = %{"hash_" & MAX(CallStack_frame_id) & "_" & #{step}}
      obj_id = %{=#{obj_id_expr}}

      if n.zero?
        return "Set #{dest} to:\t#{obj_id}\t{{NAV_REG:#{dest}}}"
      end

      last_reg = a + 2 * n - 1
      lines = []
      step_num = 1
      n.times do |i|
        key_reg = a + 2 * i
        val_reg = a + 2 * i + 1
        header = i.zero? ? "On ObjectHeap, in the first empty row, set the following values:" : "On the next empty row of ObjectHeap, set the following values:"
        # idem_skip_for_row (lib/spreadsheet_generator.py) finds the col-B
        # "key" cell by a fixed offset from each line's column letter — keep
        # the "In column A/B/C", type: sub-steps strictly consecutive, in
        # column order, or the heap idempotent-skip targets the wrong cell.
        lines << "#{step_num}. #{header}\t\t{{SELECT_VALUES}}\t{{NAV_HEAP_NEXT}}\t#{obj_id}\t=Editable_R#{key_reg}\t=Editable_R#{val_reg}"
        lines << "#{step_num}a. In column A (obj_id), type:\t#{obj_id}\t{{NAV_HEAP_NEXT_A}}"
        lines << "#{step_num}b. In column B (key), type:\t=Editable_R#{key_reg}\t{{NAV_HEAP_LAST_B:#{obj_id_expr}}}"
        lines << "#{step_num}c. In column C (value), type:\t=Editable_R#{val_reg}\t{{NAV_HEAP_LAST_C:#{obj_id_expr}}}"
        step_num += 1
      end
      ((a + 1)..last_reg).each do |reg|
        lines << "#{step_num}. Clear R#{reg}.\t\t{{NAV_REG:R#{reg}}}"
        step_num += 1
      end
      lines << "#{step_num}. Set #{dest} to:\t#{obj_id}\t{{NAV_REG:#{dest}}}"
      lines.join("\n")
    end
  end
end
