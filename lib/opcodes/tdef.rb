module Opcodes
  class Tdef < Opcode
    handles "TDEF"
    description "Define an instance method on the *target class* (the class currently being opened by an EXEC frame). The method body is the irep at index `c`. R[a] is replaced with the symbol of the method name."

    def render
      method_sym = args[1]
      irep_label = child_irep_name(args[2]) || args[2]
      reg_a = args[0]
      a_idx = reg_a.sub(/^R/, "").to_i

      # When `a >= nregs`, the compiler didn't bump nregs to cover R[a],
      # which means it knew the symbol output was never consumed (no
      # `push()` after the genop). Skip the dead "Set R[a] to symbol" step
      # — that register isn't even part of this frame.
      a_in_frame = a_idx < frame_nregs.to_i

      # idem_skip_for_row (lib/spreadsheet_generator.py) finds the col-B
      # "key" cell by a fixed offset from each line's column letter — keep
      # the "In column A/B/C, type:" sub-steps strictly consecutive, in
      # column order, or the heap idempotent-skip targets the wrong cell.
      lines = [
        "1. Switch to ObjectHeap and find the first empty row. Paste the 3 cells from this row (right of the notes column) into columns A:C.\t\t{{SELECT_VALUES}}\t{{NAV_HEAP_NEXT}}\t=Editable_R0\t#{method_sym}\t#{irep_label}",
        "2. In column A (obj_id), type:\t=Editable_R0\t{{NAV_HEAP_NEXT_A}}",
        "3. In column B (key), type:\t#{method_sym}\t{{NAV_HEAP_LAST_B:Editable_R0}}",
        "4. In column C (value), type:\t#{irep_label}\t{{NAV_HEAP_LAST_C:Editable_R0}}"
      ]
      lines << "5. Set #{reg_a} to:\t#{method_sym}\t{{NAV_REG:#{reg_a}}}" if a_in_frame
      lines.join("\n")
    end
  end
end
