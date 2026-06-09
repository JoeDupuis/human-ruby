module Opcodes
  class Array < Opcode
    handles "ARRAY"
    description "Build an Array from a contiguous range of registers and store it in R[a]. Two forms: 2-arg `ARRAY R[a] N` takes elements R[a]..R[a+N-1]; 3-arg `ARRAY R[a] R[b] N` takes elements R[b]..R[b+N-1] (this third form was OP_ARRAY2 internally). The array lives on the ObjectHeap: one `length` row plus one row per element keyed by its index."

    def render
      dest = args[0]
      a = dest.sub(/^R/, "").to_i
      if args.length == 2
        n = args[1].to_i
        first = a
      else
        n = args[2].to_i
        first = args[1].sub(/^R/, "").to_i
      end
      element_regs = (0...n).map { |i| first + i }
      step = step_number

      if step.nil?
        if n.zero?
          return [set("Build an empty Array. Set #{dest} to that empty Array.", "", link: "{{NAV_REG:#{dest}}}")]
        end
        last = "R#{element_regs.last}"
        return [set("Build an Array from R#{element_regs.first} through #{last} (#{n} elements) on the ObjectHeap. Set #{dest} to that Array.", "", link: "{{NAV_REG:#{dest}}}")]
      end

      obj_id_expr = %{"ary_" & MAX(CallStack_frame_id) & "_" & #{step}}
      obj_id = %{=#{obj_id_expr}}

      lines = []
      step_num = 1

      rows = [["length", n.to_s]]
      element_regs.each_with_index { |reg, i| rows << [i.to_s, "=Editable_R#{reg}"] }

      rows.each_with_index do |(key, value), i|
        header = i.zero? ? "On ObjectHeap, in the first empty row, set the following values:" : "On the next empty row of ObjectHeap, set the following values:"
        lines << skip("#{step_num}. #{header}", helpers: ["{{SELECT_VALUES}}", "{{NAV_HEAP_NEXT}}", obj_id, key, value, "Array"])
        lines << set("#{step_num}a. In column A (obj_id), type:", obj_id, link: "{{NAV_HEAP_NEXT_A}}")
        lines << set("#{step_num}b. In column B (key), type:", key, link: "{{NAV_HEAP_LAST_B:#{obj_id_expr}}}")
        lines << set("#{step_num}c. In column C (value), type:", value, link: "{{NAV_HEAP_LAST_C:#{obj_id_expr}}}")
        lines << set("#{step_num}d. In column D (class), type:", "Array", link: "{{NAV_HEAP_LAST_D:#{obj_id_expr}}}")
        step_num += 1
      end

      element_regs.reject { |reg| reg == a }.each do |reg|
        lines << del("#{step_num}. Clear R#{reg}.", link: "{{NAV_REG:R#{reg}}}", value: "")
        step_num += 1
      end

      lines << set("#{step_num}. Set #{dest} to (the array's obj_id):", obj_id, link: "{{NAV_REG:#{dest}}}")
      lines
    end
  end
end
