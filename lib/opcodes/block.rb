module Opcodes
  class Block < Opcode
    handles "BLOCK"
    description "Create a Proc with block semantics (loose arity, `return` is a non-local return through the enclosing method) from the irep at index `b`. Captures the current frame as its closure. The Proc lives on the ObjectHeap: it records which irep to run, the captured `self`, and the closure frame id."

    def render
      dest = args[0]
      label = child_irep_name(args[1]) || args[1].to_s
      step = step_number

      if step.nil?
        return "Wrap the body in #{args[1]} as a block Proc, capturing this frame as its closure. Set #{dest} to that block Proc.\t\t{{NAV_REG:#{dest}}}"
      end

      obj_id_expr = %{"proc_" & MAX(CallStack_frame_id) & "_" & #{step}}
      obj_id = %{=#{obj_id_expr}}

      rows = [
        ["(role)", "proc"],
        ["irep", label],
        ["self", "=Editable_R0"],
        ["closure_fid", "=MAX(CallStack_frame_id)"]
      ]

      lines = []
      step_num = 1
      rows.each_with_index do |(key, value), i|
        header = i.zero? ? "On ObjectHeap, in the first empty row, set the following values:" : "On the next empty row of ObjectHeap, set the following values:"
        lines << "#{step_num}. #{header}\t\t{{SELECT_VALUES}}\t{{NAV_HEAP_NEXT}}\t#{obj_id}\t#{key}\t#{value}\tProc"
        lines << "#{step_num}a. In column A (obj_id), type:\t#{obj_id}\t{{NAV_HEAP_NEXT_A}}"
        lines << "#{step_num}b. In column B (key), type:\t#{key}\t{{NAV_HEAP_LAST_B:#{obj_id_expr}}}"
        lines << "#{step_num}c. In column C (value), type:\t#{value}\t{{NAV_HEAP_LAST_C:#{obj_id_expr}}}"
        lines << "#{step_num}d. In column D (class), type:\tProc\t{{NAV_HEAP_LAST_D:#{obj_id_expr}}}"
        step_num += 1
      end

      lines << "#{step_num}. Set #{dest} to (the Proc's obj_id):\t#{obj_id}\t{{NAV_REG:#{dest}}}"
      lines.join("\n")
    end
  end
end
