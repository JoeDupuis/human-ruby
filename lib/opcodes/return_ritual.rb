module Opcodes
  module ReturnRitual
    def return_ritual(return_value: nil, value_already_in_r0: false, kind: :normal)
      unwind = case kind
               when :return_blk
                 "Walk up CallStack to the enclosing method's frame, deleting every frame from ▶ up to (and including) that one. The new ▶ row will be the method's caller."
               when :break
                 "Walk up CallStack to the method that yielded into this block. Delete every frame from ▶ up to (and including) that one. The new ▶ row will be the method's caller."
               else
                 "Delete the row marked ▶ from CallStack (the active frame). The next-largest frame_id below becomes the new ▶."
               end

      step = 1
      lines = []

      if value_already_in_r0
        lines << "#{step}. Already in R0 (returning `self`)."
      elsif return_value
        lines << "#{step}. Set R0 to:\t#{return_value}\t{{NAV_REG:R0}}"
      else
        lines << "#{step}. Set R0 to the return value.\t\t{{NAV_REG:R0}}"
      end
      step += 1

      vmstack_link = %{=HYPERLINK("#VMStack_returning", "→ select Returning cells")}
      lines << "#{step}. Switch to VMStack. Copy the Returning column (gray, formula-driven) into the Editable column (yellow) for the entire stack.\t\t#{vmstack_link}"
      step += 1

      env_lines, step = build_env_snapshot_lines(start_step: step)
      lines.concat(env_lines)

      lines << "#{step}. #{unwind}\t\t{{NAV_CS_ACTIVE_CELLS}}"
      step += 1

      callstack_count = "COUNTA(CallStack_irep)"
      # The active row on CallStack BECOMES the caller after the delete step,
      # so MAX(frame_id) yields the caller id at the steps that follow.
      caller_id = "IFERROR(MAX(CallStack_frame_id), 0)"
      caller_match = "MATCH(#{caller_id}, CallStack_frame_id, 0)"
      caller_irep = "INDEX(CallStack_irep, #{caller_match})"
      caller_parked = "INDEX(CallStack_parked_at, #{caller_match})"
      sheet_lookup = "VLOOKUP(#{caller_irep}, Registry_IREPs, 2, FALSE)"
      value_col = "VLOOKUP(#{caller_irep}, Registry_IREPs, 6, FALSE)"
      step_row_at = %(VLOOKUP(#{caller_irep} & "|" & #{caller_parked}, Registry_StepRows, 2, FALSE))
      entry_row_at = %(VLOOKUP(#{caller_irep} & "|0", Registry_StepRows, 2, FALSE))

      clear_notes_step = step
      clear_notes_desc =
        "=IF(#{callstack_count} = 0," \
        " \"#{clear_notes_step}. No caller — nothing to clear.\"," \
        " \"#{clear_notes_step}. Clear the notes column of the sheet you're returning to —" \
        " they belong to the call that just returned:\")"
      clear_notes_link =
        "=IF(#{callstack_count} = 0, \"\"," \
        " HYPERLINK(\"#Nav_prep_notes\", \"→ select Notes to delete\"))"
      lines << "#{clear_notes_desc}\t#{clear_notes_link}"
      step += 1

      resume_step = step
      desc_formula =
        "=IF(#{callstack_count} = 0, " \
        "\"#{resume_step}. No caller — the program ends here. Stop executing.\"," \
        " IFERROR(IF(#{caller_parked}=\"\"," \
        " \"#{resume_step}. Resume at frame entry of sheet irep_\" & #{caller_irep} & \". Click here to jump:\"," \
        " \"#{resume_step}. Resume on step \" & #{caller_parked} & \" of sheet irep_\" & #{caller_irep} & \". Click here to jump:\")," \
        " \"#{resume_step}. Resume on the caller's parked step. Click here to jump:\"))"
      link_formula =
        "=IF(#{callstack_count} = 0, \"\"," \
        " IFERROR(IF(#{caller_parked}=\"\"," \
        " HYPERLINK(\"#'\" & #{sheet_lookup} & \"'!\" & ADDRESS(#{entry_row_at}, #{value_col}, 4, TRUE), \"→ jump to frame entry\")," \
        " HYPERLINK(\"#'\" & #{sheet_lookup} & \"'!\" & ADDRESS(#{step_row_at}, #{value_col}, 4, TRUE), \"→ jump to step\")), \"\"))"
      lines << "#{desc_formula}\t#{link_formula}"

      lines.join("\n")
    end

    # Heavy-RETURN snapshot. If any descendant Procs (created via
    # LAMBDA/BLOCK inside this frame's irep) reference our locals via
    # depth=0 GETUPVAR/SETUPVAR, we must persist those slots into an env
    # row on ObjectHeap before the frame is deleted. The env is named
    # `env_<our_frame_id>` so GETUPVAR can find it later via the proc's
    # `closure_frame_id`. Returns `[lines, next_step]`.
    def build_env_snapshot_lines(start_step:)
      slots = captured_slots
      return [[], start_step] if slots.empty?

      env_id_expr = %{"env_" & MAX(CallStack_frame_id)}
      env_id = %{=#{env_id_expr}}

      # Heuristic skip: if no proc on ObjectHeap captured this frame, the
      # snapshot is a no-op. Render the *count* of captures so the human
      # can see whether to expand the sub-steps.
      captures_count =
        %{=COUNTIF(ObjectHeap_class_key_value, "Proc|closure_frame_id|" & MAX(CallStack_frame_id))}

      lines = []
      step = start_step

      # IFERROR-driven conditional: tell the human exactly what to do
      # depending on whether any Procs captured this frame. The Value
      # column shows the live count for clarity.
      count_expr = %{COUNTIF(ObjectHeap_class_key_value, "Proc|closure_frame_id|" & MAX(CallStack_frame_id))}
      # Number of snapshot sub-step rows that follow this check (each slot
      # gets one header row + 4 column rows = 5 rows on the irep sheet).
      snapshot_sub_rows = slots.size * 5
      next_sub_step = step + 1
      after_snapshot_sub_step = step + slots.size + 1

      no_capture = %{"#{step}. No Proc captured this frame — skip the next #{snapshot_sub_rows} sub-step row(s) below and continue at sub-step #{after_snapshot_sub_step} (delete the ▶ frame)."}
      with_capture = %{"#{step}. " & #{count_expr} & " Proc(s) captured this frame — for each captured slot below, append the env row to ObjectHeap. Continue with sub-step #{next_sub_step}."}
      check_desc = "=IF(#{count_expr} = 0, #{no_capture}, #{with_capture})"

      # No hyperlink: sub-steps within a single opcode aren't addressable
      # via Registry_StepRows (that maps opcode-level steps). The human
      # scrolls past the snapshot rows on the same RETURN block.
      lines << "#{check_desc}\t#{captures_count}"
      step += 1

      slots.each_with_index do |slot, i|
        key = "slot_#{slot}"
        value_formula = "=Editable_R#{slot}"
        header = i.zero? ? "On ObjectHeap, in the first empty row, set the following values:" : "On the next empty row of ObjectHeap, set the following values:"
        lines << "#{step}. #{header}\t\t{{SELECT_VALUES}}\t{{NAV_HEAP_NEXT}}\t#{env_id}\t#{key}\t#{value_formula}\tEnv"
        lines << "#{step}a. In column A (obj_id), type:\t#{env_id}\t{{NAV_HEAP_NEXT_A}}"
        lines << "#{step}b. In column B (key), type:\t#{key}\t{{NAV_HEAP_LAST_B:#{env_id_expr}}}"
        lines << "#{step}c. In column C (value), type the current value of R#{slot} (paste as value — formula must not survive):\t#{value_formula}\t{{NAV_HEAP_LAST_C:#{env_id_expr}}}"
        lines << "#{step}d. In column D (class), type:\tEnv\t{{NAV_HEAP_LAST_D:#{env_id_expr}}}"
        step += 1
      end

      [lines, step]
    end
  end
end
