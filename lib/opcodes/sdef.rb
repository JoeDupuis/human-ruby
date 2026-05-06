module Opcodes
  class Sdef < Opcode
    handles "SDEF"
    description "Define a singleton method on the object in R[a] (i.e. `def obj.name`). The method body is the irep at index `c`. R[a] is replaced with the symbol of the method name."

    def render
      method_sym = args[1]
      <<~STEPS.strip
        Attach singleton method #{method_sym} to the object in #{args[0]}:
        1. Read the receiver's obj_id from #{args[0]}.
        2. Look up #{args[2]} in this irep's CHILD IREPS table — that gives the callee irep name.
        3. On ObjectHeap, find or append the receiver's `singleton_methods` row, and add: `#{method_sym} → <irep name from #{args[2]}>`.
        4. Put the symbol #{method_sym} in #{args[0]}.
      STEPS
    end
  end
end
