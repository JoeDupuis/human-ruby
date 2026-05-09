module Opcodes
  module SendRitual
    def send_ritual(receiver_kind:, dest:, method_sym:, arg_phrase:, with_block: false)
      next_step = step_number ? step_number + 1 : "(this step + 1)"
      a = a_index_for(dest)
      irep_lookup = build_irep_lookup(receiver_kind, dest, method_sym)
      caller_irep = irep_name.to_s.gsub('"', '""')
      caller_match = %(MATCH("#{caller_irep}", CallStack_irep, 0))
      caller_frame_id = "INDEX(CallStack_frame_id, #{caller_match})"
      caller_base = "INDEX(CallStack_base, #{caller_match})"
      resume_step_line = build_resume_step(receiver_kind, dest, method_sym)

      <<~STEPS.strip
        Call-and-park ritual (#{method_sym} on #{kind_label(receiver_kind, dest)}):
        1. On CallStack, in the row marked ▶ (column A), set parked_at_step:\t#{next_step}
        2. In the same row, set return_into_reg:\t#{dest}
        3. Switch to VMStack. Copy the Returning column (gray, formula-driven) into the Editable column (yellow) for the entire stack. This commits your pending edits.
        4. Switch back to CallStack. Append a new row at the bottom with these values:
        5. frame_id:\t=#{caller_frame_id} + 1
        6. irep:\t#{irep_lookup}
        7. base_offset:\t=#{caller_base} + #{a}*8
        8. parked_at_step: leave empty (this becomes the active frame)
        9. return_into_reg:\t#{dest}
        #{resume_step_line}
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

    def irep_lookup_inner(kind, dest, method_sym)
      reg_a = a_index_for(dest)
      key_lit = method_sym.to_s.gsub('"', '""')
      receiver = case kind
                 when :self then "Editable_R0"
                 when :explicit then "Editable_R#{reg_a}"
                 end
      return nil unless receiver
      [
        receiver,
        "INDEX(ObjectHeap_value, MATCH(#{receiver} & \"|#{key_lit}\", ObjectHeap_lookup_key, 0))"
      ]
    end

    def build_irep_lookup(kind, dest, method_sym)
      pair = irep_lookup_inner(kind, dest, method_sym)
      if pair
        receiver, inner = pair
        "=IFERROR(#{inner}, \"(no row matching #{receiver}+#{method_sym} on ObjectHeap yet)\")"
      else
        "(look up #{method_sym} on ObjectHeap)"
      end
    end

    def build_resume_step(kind, dest, method_sym)
      pair = irep_lookup_inner(kind, dest, method_sym)
      if pair
        _receiver, inner = pair
        sheet_lookup = "VLOOKUP(#{inner}, Registry_IREPs, 2, FALSE)"
        desc = %{=IFERROR("10. Go to the " & #{sheet_lookup} & " sheet and follow its instructions from step 0. Click the link to jump to the sheet:", "10. Add a row on ObjectHeap matching #{method_sym} on the receiver, then re-check this step.")}
        link = %{=IFERROR(HYPERLINK("#'" & #{sheet_lookup} & "'!A1", "→ " & #{sheet_lookup}), "(callee not on ObjectHeap yet)")}
        "#{desc}\t#{link}"
      else
        "10. On CallStack, click the new row's resume_link (column G) to jump to the callee. Begin at step 0 (frame entry)."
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
