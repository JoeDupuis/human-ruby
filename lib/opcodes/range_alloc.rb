module Opcodes
  module RangeAlloc
    def render_range_alloc(inclusive:)
      dest = args[0]
      a = dest.sub(/^R/, "").to_i
      begin_reg = a
      end_reg = a + 1
      step = step_number

      if step.nil?
        kind = inclusive ? "inclusive" : "exclusive"
        return [set("Build an #{kind} Range from the value in R#{begin_reg} to the value in R#{end_reg} on the ObjectHeap. Set #{dest} to that Range.", "", link: "{{NAV_REG:#{dest}}}")]
      end

      obj_id_expr = %{"range_" & MAX(CallStack_frame_id) & "_" & #{step}}
      obj_id      = %{=#{obj_id_expr}}

      exclusive_value = inclusive ? "0" : "1"

      rows = [
        ["begin",     "=Editable_R#{begin_reg}"],
        ["end",       "=Editable_R#{end_reg}"],
        ["exclusive", exclusive_value]
      ]

      lines = []
      step_num = 1
      rows.each_with_index do |(key, value), i|
        header = i.zero? ? "On ObjectHeap, in the first empty row, set the following values:" : "On the next empty row of ObjectHeap, set the following values:"
        lines << skip("#{step_num}. #{header}", helpers: ["{{SELECT_VALUES}}", "{{NAV_HEAP_NEXT}}", obj_id, key, value, "Range"])
        lines << set("#{step_num}a. In column A (obj_id), type:", obj_id, link: "{{NAV_HEAP_NEXT_A}}")
        lines << set("#{step_num}b. In column B (key), type:", key, link: "{{NAV_HEAP_LAST_B:#{obj_id_expr}}}")
        lines << set("#{step_num}c. In column C (value), type:", value, link: "{{NAV_HEAP_LAST_C:#{obj_id_expr}}}")
        lines << set("#{step_num}d. In column D (class), type:", "Range", link: "{{NAV_HEAP_LAST_D:#{obj_id_expr}}}")
        step_num += 1
      end

      [begin_reg, end_reg].reject { |reg| reg == a }.each do |reg|
        lines << del("#{step_num}. Clear R#{reg}.", link: "{{NAV_REG:R#{reg}}}", value: "")
        step_num += 1
      end

      lines << set("#{step_num}. Set #{dest} to (the Range's obj_id):", obj_id, link: "{{NAV_REG:#{dest}}}")
      lines
    end
  end
end
