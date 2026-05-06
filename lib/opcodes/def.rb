module Opcodes
  class Def < Opcode
    handles "DEF"
    description "Define a method on the class in R[a], using the Proc/Lambda in R[a+1] as the body. R[a] is replaced with the symbol of the method name."

    def render
      src = args[2].to_s.delete("()")
      method_sym = args[1]
      <<~STEPS.strip
        Attach method #{method_sym}:
        1. Read the class's obj_id from #{args[0]}.
        2. Read the method-Proc marker from #{src} — it carries the callee irep name set by the prior METHOD op.
        3. On ObjectHeap, find that class's `methods` row (or append one if it doesn't exist) and add an entry: `#{method_sym} → <irep name from #{src}>`.
        4. Put the symbol #{method_sym} in #{args[0]}.
      STEPS
    end
  end
end
