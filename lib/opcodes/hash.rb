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
        return [set("Build an empty Hash. Set #{dest} to that empty Hash.", "", link: "{{NAV_REG:#{dest}}}")] if n.zero?
        last = reg_at(dest, n * 2 - 1)
        return [set("Build a Hash with #{n} pair(s) read from #{dest} through #{last} (alternating key, value). Set #{dest} to that Hash.", "", link: "{{NAV_REG:#{dest}}}")]
      end

      obj_id_expr = %{"hash_" & MAX(CallStack_frame_id) & "_" & #{step}}
      obj_id = %{=#{obj_id_expr}}

      if n.zero?
        return [set("Set #{dest} to:", obj_id, link: "{{NAV_REG:#{dest}}}")]
      end

      last_reg = a + 2 * n - 1
      lines = []
      step_num = 1
      n.times do |i|
        key_reg = a + 2 * i
        val_reg = a + 2 * i + 1
        header = i.zero? ? "On ObjectHeap, in the first empty row, set the following values:" : "On the next empty row of ObjectHeap, set the following values:"
        lines << skip("#{step_num}. #{header}", helpers: ["{{SELECT_VALUES}}", "{{NAV_HEAP_NEXT}}", obj_id, "=Editable_R#{key_reg}", "=Editable_R#{val_reg}"])
        lines << set("#{step_num}a. In column A (obj_id), type:", obj_id, link: "{{NAV_HEAP_NEXT_A}}")
        lines << set("#{step_num}b. In column B (key), type:", "=Editable_R#{key_reg}", link: "{{NAV_HEAP_LAST_B:#{obj_id_expr}}}")
        lines << set("#{step_num}c. In column C (value), type:", "=Editable_R#{val_reg}", link: "{{NAV_HEAP_LAST_C:#{obj_id_expr}}}")
        step_num += 1
      end
      ((a + 1)..last_reg).each do |reg|
        lines << del("#{step_num}. Clear R#{reg}.", link: "{{NAV_REG:R#{reg}}}", value: "")
        step_num += 1
      end
      lines << set("#{step_num}. Set #{dest} to:", obj_id, link: "{{NAV_REG:#{dest}}}")
      lines
    end
  end
end
