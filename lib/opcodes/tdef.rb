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

      lines = [
        skip("1. Switch to ObjectHeap and find the first empty row. Paste the 3 cells from this row (right of the notes column) into columns A:C.", helpers: ["{{SELECT_VALUES}}", "{{NAV_HEAP_NEXT}}", "=Editable_R0", method_sym, irep_label]),
        set("2. In column A (obj_id), type:", "=Editable_R0", link: "{{NAV_HEAP_NEXT_A}}"),
        set("3. In column B (key), type:", method_sym, link: "{{NAV_HEAP_LAST_B:Editable_R0}}"),
        set("4. In column C (value), type:", irep_label, link: "{{NAV_HEAP_LAST_C:Editable_R0}}")
      ]
      lines << set("5. Set #{reg_a} to:", method_sym, link: "{{NAV_REG:#{reg_a}}}") if a_in_frame
      lines
    end
  end
end
