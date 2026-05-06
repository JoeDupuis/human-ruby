module Opcodes
  class Tdef < Opcode
    handles "TDEF"
    description "Define an instance method on the *target class* (the class currently being opened by an EXEC frame). The method body is the irep at index `c`. R[a] is replaced with the symbol of the method name."

    def render
      method_sym = args[1]
      <<~STEPS.strip
        Attach instance method #{method_sym} to the target class:
        1. The target class is `self` — the class object opened by the surrounding EXEC frame. Read its obj_id from R0.
        2. Look up #{args[2]} in this irep's CHILD IREPS table — that gives the callee irep name.
        3. On ObjectHeap, find the target class's `methods` row (append one if absent) and add: `#{method_sym} → <irep name from #{args[2]}>`.
        4. Put the symbol #{method_sym} in #{args[0]}.
      STEPS
    end
  end
end
