module Opcodes
  class Sdef < Opcode
    handles "SDEF"
    description "Define a singleton method on the object in R[a] (i.e. `def obj.name`). The method body is the irep at index `c`. R[a] is replaced with the symbol of the method name."

    def render
      method_sym = args[1]
      <<~STEPS.strip
        Attach singleton method #{method_sym} to the object in #{args[0]}:
        1. Read #{args[0]}'s value — that's the receiver's obj_id.
        2. Look up #{args[2]} in this irep's CHILD IREPS table — the link label is the callee's irep name.
        3. Switch to ObjectHeap and find the first empty row. Type the obj_id from step 1 into column A, the symbol `#{method_sym}` into column B (key), and the irep name from step 2 into column C (value). Columns D (class), E (cell_ref), and F (link) auto-fill. (Singleton methods sit on the receiver's row directly — SEND looks here first.)
        4. Type the symbol `#{method_sym}` into #{args[0]}.
      STEPS
    end
  end
end
