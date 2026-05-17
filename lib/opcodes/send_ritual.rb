module Opcodes
  module SendRitual
    def send_ritual(receiver_kind:, dest:, method_sym:, arg_phrase:, with_block: false)
      send_ritual_body(receiver_kind: receiver_kind, dest: dest, method_sym: method_sym, arg_phrase: arg_phrase, start_step: 1).join("\n")
    end

    # Returns the SEND ritual sub-step lines (no header) starting from the
    # given step number. Use this when stitching the ritual after other
    # steps (e.g. allocation in `:new`) that already share the same step
    # counter.
    def send_ritual_body(receiver_kind:, dest:, method_sym:, arg_phrase:, with_block: false, start_step: 1)
      next_step = step_number ? step_number + 1 : "(this step + 1)"
      a = a_index_for(dest)
      irep_lookup = build_irep_lookup(receiver_kind, dest, method_sym)
      caller_irep = irep_name.to_s.gsub('"', '""')
      caller_match = %(MATCH("#{caller_irep}", CallStack_irep, 0))
      caller_frame_id = "INDEX(CallStack_frame_id, #{caller_match})"
      caller_base = "INDEX(CallStack_base, #{caller_match})"

      arity_n, arity_nk = arg_phrase[:arity]

      lines = []
      step = start_step
      lines << "#{step}. Switch to CallStack and set these on the row marked ▶:\t\t{{SELECT_VALUES}}\t{{NAV_CS_PARKED}}\t#{next_step}\t#{dest}"
      lines << "#{step}a. parked_at_step (column E):\t#{next_step}\t{{NAV_CS_PARKED}}"
      lines << "#{step}b. return_into_reg (column F):\t#{dest}\t{{NAV_CS_RETURN}}"
      step += 1

      pack_lines, step = build_kwarg_pack_lines(step, dest, arity_n, arity_nk, "#{caller_frame_id} + 1")
      lines.concat(pack_lines)

      vmstack_link = %{=HYPERLINK("#VMStack_returning", "→ select Returning cells")}
      lines << "#{step}. Switch to VMStack. Copy the Returning column (gray, formula-driven) into the Editable column (yellow) for the entire stack. This commits your pending edits.\t\t#{vmstack_link}"
      step += 1
      lines << "#{step}. Switch back to CallStack. Append a new row at the bottom with these values:\t\t{{SELECT_VALUES}}\t{{NAV_CS_NEXT}}\t=#{caller_frame_id} + 1\t#{irep_lookup}\t=#{caller_base} + #{a}*8\t\t#{dest}"
      step += 1
      lines << "#{step}. frame_id:\t=#{caller_frame_id} + 1\t{{NAV_CS_NEXT_B}}"
      step += 1
      lines << "#{step}. irep:\t#{irep_lookup}\t{{NAV_CS_NEXT_C}}"
      step += 1
      lines << "#{step}. base_offset:\t=#{caller_base} + #{a}*8\t{{NAV_CS_NEXT_D}}"
      step += 1
      lines << "#{step}. parked_at_step: clear this cell — it must stay empty (this becomes the active frame).\t\t{{NAV_CS_NEXT_E}}"
      step += 1
      lines << "#{step}. return_into_reg:\t#{dest}\t{{NAV_CS_NEXT_F}}"
      step += 1

      lines << build_resume_step(receiver_kind, dest, method_sym, step_num: step)
      lines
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
      a_n = dest.sub(/^R/, "")
      n, _ = arity
      arg_clause =
        case n
        when :splat then " Pass the splatted array in #{first} as the constructor args."
        when 0 then ""
        when 1 then " Pass the value in #{first} as the constructor arg."
        else " Pass the values in #{first}..#{reg_at(dest, n)} as the constructor args."
        end
      class_name_lookup = %{=IFERROR(INDEX(ObjectHeap_value, MATCH(Editable_R#{a_n} & "|name", ObjectHeap_lookup_key, 0)), IFERROR(INDEX(ObjectHeap_class, MATCH(Editable_R#{a_n}, ObjectHeap_obj_id, 0)), ""))}
      next_obj_id_formula = %{="obj_" & (1 + MAX(ObjectHeap_obj_id_num))}
      current_max_obj_id_formula = %{="obj_" & MAX(ObjectHeap_obj_id_num)}
      <<~STEPS.strip
        1. On the next empty row of ObjectHeap, set the following values:\t\t{{SELECT_VALUES}}\t{{NAV_HEAP_NEXT}}\t#{next_obj_id_formula}\t(role)\tinstance\t#{class_name_lookup}
        1a. In column A (obj_id), type:\t#{next_obj_id_formula}\t{{NAV_HEAP_NEXT_A}}
        1b. In column B (key), type:\t(role)\t{{NAV_HEAP_LAST_B:"obj_" & MAX(ObjectHeap_obj_id_num)}}
        1c. In column C (value), type:\tinstance\t{{NAV_HEAP_LAST_C:"obj_" & MAX(ObjectHeap_obj_id_num)}}
        1d. In column D (class), type:\t#{class_name_lookup}\t{{NAV_HEAP_LAST_D:"obj_" & MAX(ObjectHeap_obj_id_num)}}
        2. Set #{dest} to (the obj_id you just appended above):\t#{current_max_obj_id_formula}\t{{NAV_REG:#{dest}}}
        3. Run the class's `initialize` method on the new instance using the SEND ritual against #{dest} (each SETIV inside `initialize` adds one more row to ObjectHeap for that ivar).#{arg_clause}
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

      # Direct lookup: receiver's own row (catches singleton methods, and
      # for class objects catches their class-defined methods).
      direct = "INDEX(ObjectHeap_value, MATCH(#{receiver} & \"|#{key_lit}\", ObjectHeap_lookup_key, 0))"

      # Class-chain lookup: read the receiver's `class` column on heap, find
      # that class on heap, then look the method up on it. Handles the
      # `Bob.new.megatest` case where the receiver is an instance and the
      # method is defined on its class.
      receiver_class_name = "INDEX(ObjectHeap_class, MATCH(#{receiver}, ObjectHeap_obj_id, 0))"
      class_obj_id = "INDEX(ObjectHeap_obj_id, MATCH(\"Class|name|\" & #{receiver_class_name}, ObjectHeap_class_key_value, 0))"
      via_class = "INDEX(ObjectHeap_value, MATCH(#{class_obj_id} & \"|#{key_lit}\", ObjectHeap_lookup_key, 0))"

      combined = "IFERROR(#{direct}, #{via_class})"
      [receiver, combined]
    end

    def build_irep_lookup(kind, dest, method_sym)
      pair = irep_lookup_inner(kind, dest, method_sym)
      if pair
        receiver, inner = pair
        "=IFERROR(#{inner}, \"(method #{method_sym} not found on #{receiver} or its class)\")"
      else
        "(look up #{method_sym} on ObjectHeap)"
      end
    end

    def build_resume_step(kind, dest, method_sym, step_num: 10)
      pair = irep_lookup_inner(kind, dest, method_sym)
      if pair
        _receiver, inner = pair
        sheet_lookup = "VLOOKUP(#{inner}, Registry_IREPs, 2, FALSE)"
        entry_row = "VLOOKUP(#{inner} & \"|0\", Registry_StepRows, 2, FALSE)"
        value_col = "VLOOKUP(#{inner}, Registry_IREPs, 6, FALSE)"
        desc = %{=IFERROR("#{step_num}. Go to the " & #{sheet_lookup} & " sheet and follow its instructions from step 0. Click the link to jump to the sheet:", "#{step_num}. Add a row on ObjectHeap matching #{method_sym} on the receiver, then re-check this step.")}
        link = %{=IFERROR(HYPERLINK("#'" & #{sheet_lookup} & "'!" & ADDRESS(#{entry_row}, #{value_col}, 4, TRUE), "→ " & #{sheet_lookup}), "(callee not on ObjectHeap yet)")}
        "#{desc}\t#{link}"
      else
        "#{step_num}. On CallStack, click the new row's resume_link (column G) to jump to the callee. Begin at step 0 (frame entry)."
      end
    end

    def build_kwarg_pack_lines(start_step, dest, n, nk, new_frame_id_expr)
      return [[], start_step] unless nk.is_a?(Integer) && nk > 0 && n.is_a?(Integer)
      a = a_index_for(dest).to_i
      first_pair_reg = a + n + 1
      last_pair_reg = a + n + 2 * nk
      obj_id_formula = %{="kwargs_" & (#{new_frame_id_expr})}
      kw_expr = %{"kwargs_" & (#{new_frame_id_expr})}
      lines = []
      step = start_step
      nk.times do |i|
        key_reg = first_pair_reg + 2 * i
        val_reg = first_pair_reg + 2 * i + 1
        header = i.zero? ? "On ObjectHeap, in the first empty row, set the following values:" : "On the next empty row of ObjectHeap, set the following values:"
        lines << "#{step}. #{header}\t\t{{SELECT_VALUES}}\t{{NAV_HEAP_NEXT}}\t#{obj_id_formula}\t=Editable_R#{key_reg}\t=Editable_R#{val_reg}"
        lines << "#{step}a. In column A (obj_id), type:\t#{obj_id_formula}\t{{NAV_HEAP_NEXT_A}}"
        lines << "#{step}b. In column B (key), type:\t=Editable_R#{key_reg}\t{{NAV_HEAP_LAST_B:#{kw_expr}}}"
        lines << "#{step}c. In column C (value), type:\t=Editable_R#{val_reg}\t{{NAV_HEAP_LAST_C:#{kw_expr}}}"
        step += 1
      end
      (first_pair_reg..last_pair_reg).each do |reg|
        lines << "#{step}. Clear R#{reg}.\t\t{{NAV_REG:R#{reg}}}"
        step += 1
      end
      [lines, step]
    end

    def block_reg_offset(arity)
      n, nk = arity
      base = n.is_a?(Integer) ? n : 1
      kw = nk.is_a?(Integer) ? nk * 2 : (nk == :splat ? 1 : 0)
      base + kw + 1
    end
  end
end
