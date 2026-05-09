module Opcodes
  class Tdef < Opcode
    handles "TDEF"
    description "Define an instance method on the *target class* (the class currently being opened by an EXEC frame). The method body is the irep at index `c`. R[a] is replaced with the symbol of the method name."

    def render
      method_sym = args[1]
      irep_label = child_irep_name(args[2]) || args[2]
      reg_a = args[0].sub(/^R/, "")
      <<~STEPS.strip
        Attach instance method #{method_sym} to the target class:
        1. Switch to ObjectHeap and find the first empty row.
        2. In column A (obj_id), type:\t=Editable_R0
        3. In column C (key), type:\t#{method_sym}
        4. In column D (value), type:\t#{irep_label}
        5. Switch back to this sheet. In Register #{args[0]} ({{REG_CELL:#{reg_a}}}), type:\t#{method_sym}
      STEPS
    end
  end
end
