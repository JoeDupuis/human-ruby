module Opcodes
  class Sdef < Opcode
    handles "SDEF"
    description "Define a singleton method on the object in R[a] (i.e. `def obj.name`). The method body is the irep at index `c`. R[a] is replaced with the symbol of the method name."

    def render
      method_sym = args[1]
      irep_label = child_irep_name(args[2]) || args[2]
      a_n = args[0].sub(/^R/, "")
      [
        set("1. Read #{args[0]}'s value — that's the receiver's obj_id.", ""),
        set("2. Look up #{args[2]} in this irep's CHILD IREPS table — the link label is the callee's irep name.", ""),
        set("3. On ObjectHeap, find the first empty row. Paste the 3 cells from this row (right of the notes column) into columns A:C. (Column D class auto-fills. Singleton methods sit on the receiver's row directly — SEND looks here first.)", "", paste: ["{{SELECT_VALUES}}", "{{NAV_HEAP_NEXT}}", "=Editable_R#{a_n}", method_sym, irep_label]),
        set("4. Type the symbol #{method_sym} into #{args[0]}.", ""),
      ]
    end
  end
end
