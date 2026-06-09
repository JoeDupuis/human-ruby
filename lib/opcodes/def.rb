module Opcodes
  class Def < Opcode
    handles "DEF"
    description "Define a method on the class in R[a], using the Proc/Lambda in R[a+1] as the body. R[a] is replaced with the symbol of the method name."

    def render
      src_reg = args[2].to_s.delete("()")
      src_n = src_reg.sub(/^R/, "")
      a_n = args[0].sub(/^R/, "")
      method_sym = args[1]
      [
        set("1. Read #{args[0]}'s value — that's the class's obj_id.", ""),
        set("2. Read the method-Proc marker from #{src_reg} — it carries the callee irep name set by the prior METHOD op.", ""),
        set("3. On ObjectHeap, find the first empty row. Paste the 3 cells from this row (right of the notes column) into columns A:C. (Column D class auto-fills via VLOOKUP from a prior row of the same obj_id.)", "", paste: ["{{SELECT_VALUES}}", "{{NAV_HEAP_NEXT}}", "=Editable_R#{a_n}", method_sym, "=Editable_R#{src_n}"]),
        set("4. Type the symbol #{method_sym} into #{args[0]}.", ""),
      ]
    end
  end
end
