module Opcodes
  class Def < Opcode
    handles "DEF"
    description "Define a method on the class in R[a], using the Proc/Lambda in R[a+1] as the body. R[a] is replaced with the symbol of the method name."

    def render
      src = args[2].to_s.delete("()")
      method_sym = args[1]
      <<~STEPS.strip
        Attach method #{method_sym}:
        1. Read #{args[0]}'s value — that's the class's obj_id.
        2. Read the method-Proc marker from #{src} — it carries the callee irep name set by the prior METHOD op.
        3. Switch to ObjectHeap and find the first empty row. Type the obj_id from step 1 into column A, the symbol `#{method_sym}` into column C (key), and the irep name from step 2 into column D (value). Columns B (class), E (cell_ref), and F (link) auto-fill.
        4. Type the symbol `#{method_sym}` into #{args[0]}.
      STEPS
    end
  end
end
