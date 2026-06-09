module Opcodes
  class Block < Opcode
    handles "BLOCK"
    description "Create a Proc with block semantics (loose arity, `return` is a non-local return through the enclosing method) from the irep at index `b`. Captures the current frame as its closure: records the parent proc (`upper`) and the frame_id whose locals will be snapshotted at that frame's RETURN."

    def render
      dest = args[0]
      label = child_irep_name(args[1]) || args[1].to_s
      step = step_number

      if step.nil?
        return [set("Wrap the body in #{args[1]} as a block Proc, capturing this frame as its closure. Set #{dest} to that block Proc.", "", link: "{{NAV_REG:#{dest}}}")]
      end

      obj_id_expr = %{"proc_" & MAX(CallStack_frame_id) & "_" & #{step}}
      obj_id = %{=#{obj_id_expr}}
      active_proc_id = %{INDEX(CallStack_proc_id, MATCH(MAX(CallStack_frame_id), CallStack_frame_id, 0))}
      qual = qualified_editable_ref

      rows = [
        ["(role)", "proc"],
        ["irep", label],
        ["self", "=#{qual.call(0)}"],
        ["upper", "=#{active_proc_id}"],
        ["closure_frame_id", "=MAX(CallStack_frame_id)"]
      ]

      lines = []
      step_num = 1
      rows.each_with_index do |(key, value), i|
        header = i.zero? ? "On ObjectHeap, in the first empty row, set the following values:" : "On the next empty row of ObjectHeap, set the following values:"
        lines << skip("#{step_num}. #{header}", helpers: ["{{SELECT_VALUES}}", "{{NAV_HEAP_NEXT}}", obj_id, key, value, "Proc"])
        lines << set("#{step_num}a. In column A (obj_id), type:", obj_id, link: "{{NAV_HEAP_NEXT_A}}")
        lines << set("#{step_num}b. In column B (key), type:", key, link: "{{NAV_HEAP_LAST_B:#{obj_id_expr}}}")
        lines << set("#{step_num}c. In column C (value), type:", value, link: "{{NAV_HEAP_LAST_C:#{obj_id_expr}}}")
        lines << set("#{step_num}d. In column D (class), type:", "Proc", link: "{{NAV_HEAP_LAST_D:#{obj_id_expr}}}")
        step_num += 1
      end

      lines << set("#{step_num}. Set #{dest} to (the Proc's obj_id):", obj_id, link: "{{NAV_REG:#{dest}}}")
      lines
    end
  end
end
