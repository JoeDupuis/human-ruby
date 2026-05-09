module Opcodes
  module SendRitual
    def send_ritual(receiver_kind:, dest:, method_sym:, arg_phrase:, with_block: false)
      next_step = step_number ? step_number + 1 : "(this step + 1)"
      block_clause =
        if with_block
          " The block to use is in #{reg_at(dest, block_reg_offset(arg_phrase[:arity]))} (the register right after the args)."
        else
          ""
        end
      receiver_clause = build_receiver_clause(receiver_kind, dest, method_sym)

      <<~STEPS.strip
        Call-and-park ritual:
        1. Park yourself: on CallStack, find the row for this frame and set parked_at_step = #{next_step} and return_into_reg = #{dest}.
        2. Sync VMStack: select the Returning column, copy, paste into the Editable column. Your edits since the last sync are now committed to memory.
        3. Compute the callee's base offset: new_base = (this frame's base_offset on CallStack) + #{a_index_for(dest)} × 8.
        4. #{receiver_clause}#{block_clause}
        5. Push a new CallStack row at the next free frame_id from _Registry: { frame_id: <next>, irep: <method's irep>, base_offset: new_base, parked_at_step: (empty), return_into_reg: #{dest} }. Pass #{arg_phrase[:summary]}.
        6. Click the new row's resume_link to jump to the callee's irep sheet.
        7. On the callee's sheet, copy Initial → Editable to page in the register state, then start at step 1.
      STEPS
    end

    def class_new_ritual(dest:, arity:)
      first = reg_at(dest, 1)
      n, _ = arity
      arg_clause =
        case n
        when :splat then " Pass the splatted array in #{first} as the constructor args."
        when 0 then ""
        when 1 then " Pass the value in #{first} as the constructor arg."
        else " Pass the values in #{first}..#{reg_at(dest, n)} as the constructor args."
        end
      <<~STEPS.strip
        Allocate-and-initialize ritual (Class#new short-circuit):
        1. Read next_obj_id from _Registry (or the top of ObjectHeap).
        2. Append rows to ObjectHeap for the new instance: { obj_id: obj_<n>, class: <name from #{dest}'s class row>, key: (role), value: instance }, plus one row per ivar the class will set.
        3. Increment next_obj_id.
        4. Run the class's `initialize` method on the new instance using the SEND ritual against `obj_<n>`.#{arg_clause}
        5. When initialize returns, put obj_<n> in #{dest}.
      STEPS
    end

    private

    def a_index_for(dest)
      reg_at(dest, 0).sub(/^R/, "")
    end

    def build_receiver_clause(kind, dest, method_sym)
      case kind
      when :self
        "Look up #{method_sym} on `self`: read R0 (its obj_id). On ObjectHeap, find the row where obj_id matches AND key = #{method_sym} — first try R0's obj_id directly (singleton methods + top-level defs live there), then fall back to its class's obj_id (chase via R0's `class` column → the row where class=Class AND key=name AND value matches). The matched row's `value` column holds the callee's irep name; click its `link` column to navigate."
      when :explicit
        "Look up #{method_sym} on the receiver in #{dest}: read #{dest} (an obj_id). On ObjectHeap, find the row where obj_id matches AND key = #{method_sym} — try the receiver's obj_id directly first (singleton methods), then fall back to its class's obj_id. The matched row's `value` column holds the callee's irep name; click its `link` column to navigate."
      when :super
        "Resolve `super`: starting from this frame's defining class, walk up the superclass chain in ObjectHeap (each class row's `superclass` value points to the parent's obj_id). At each class, look for a row where key = #{method_sym}. The first match's `value` column holds the callee's irep name; click its `link` column to navigate."
      else
        "Look up #{method_sym} (caller-defined). The callee's irep name should be available either statically or via ObjectHeap (row where obj_id matches AND key = #{method_sym}; read `value`)."
      end
    end

    def block_reg_offset(arity)
      n, nk = arity
      base = n.is_a?(Integer) ? n : 1
      kw = nk.is_a?(Integer) ? nk * 2 : (nk == :splat ? 1 : 0)
      base + kw + 1
    end
  end
end
