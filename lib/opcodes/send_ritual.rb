module Opcodes
  module SendRitual
    def send_ritual(receiver_kind:, dest:, method_sym:, arg_phrase:, with_block: false)
      next_step = step_number ? step_number + 1 : "(this step + 1)"
      a = a_index_for(dest)
      lookup_desc, lookup_value = build_receiver_lookup(receiver_kind, dest, method_sym, kind_label: receiver_kind)
      args_line = arg_phrase[:summary] && arg_phrase[:summary] != "no positional args" \
        ? "Args: #{arg_phrase[:summary]}.\n" : ""
      block_line = with_block ? "Block: the block to use is in #{reg_at(dest, block_reg_offset(arg_phrase[:arity]))}.\n" : ""

      <<~STEPS.strip
        Call-and-park ritual (#{method_sym} on #{kind_label(receiver_kind, dest)}):
        1. On CallStack, in the active frame's row, set parked_at_step:\t#{next_step}
        2. In the same row, set return_into_reg:\t#{dest}
        3. Switch to VMStack. Copy the Returning column (gray, formula-driven) into the Editable column (yellow) for the entire stack. This commits your pending edits.
        4. #{lookup_desc}\t#{lookup_value}
        5. ...and key matches:\t#{method_sym}
        6. Click that row's link column to navigate to the callee's irep sheet. Note the irep name (the link's label).
        7. Switch back to CallStack. Append a new row at the bottom with these values:
        8. frame_id:\t=MAX(CallStack_frame_id)+1
        9. irep: the name you noted in step 6
        10. base_offset:\t=INDEX(CallStack_base, MATCH(MAX(CallStack_frame_id), CallStack_frame_id, 0)) + #{a}*8
        11. parked_at_step: leave empty (this becomes the active frame)
        12. return_into_reg:\t#{dest}
        #{args_line}#{block_line}13. Click the new row's resume_link to jump to the callee. Begin at step 0 (frame entry).
      STEPS
    end

    def kind_label(kind, dest)
      case kind
      when :self then "`self`"
      when :explicit then "the receiver in #{dest}"
      when :super then "`super`"
      else "the receiver"
      end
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

    def build_receiver_lookup(kind, dest, method_sym, kind_label: nil)
      reg_a = a_index_for(dest)
      case kind
      when :self
        ["On ObjectHeap, find the row where obj_id matches R0:", "=Editable_R0"]
      when :explicit
        ["On ObjectHeap, find the row where obj_id matches #{dest}:", "=Editable_R#{reg_a}"]
      when :super
        ["On ObjectHeap, walk this frame's class's superclass chain. At each class, look for a row where key = #{method_sym}.", nil]
      else
        ["On ObjectHeap, find the row where obj_id matches the receiver:", nil]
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
