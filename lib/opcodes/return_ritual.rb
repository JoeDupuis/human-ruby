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

      step1 =
        if value_already_in_r0
          "1. Already in R0 (returning `self`)."
        elsif return_value
          "1. Set R0 to:\t#{return_value}\t{{NAV_REG:R0}}"
        else
          "1. Set R0 to the return value.\t\t{{NAV_REG:R0}}"
        end

      callstack_count = "COUNTA(CallStack_irep)"
      # Step 4 is read AFTER step 3 deletes the ▶ row, so the active frame on
      # CallStack at that moment IS the caller. Use MAX(frame_id) as the caller
      # id, falling back to LARGE(...,2) if step 4 is peeked at before step 3.
      caller_id = "IFERROR(MAX(CallStack_frame_id), 0)"
      caller_match = "MATCH(#{caller_id}, CallStack_frame_id, 0)"
      caller_irep = "INDEX(CallStack_irep, #{caller_match})"
      caller_parked = "INDEX(CallStack_parked_at, #{caller_match})"
      sheet_lookup = "VLOOKUP(#{caller_irep}, Registry_IREPs, 2, FALSE)"
      value_col = "VLOOKUP(#{caller_irep}, Registry_IREPs, 6, FALSE)"
      step_row_at = %(VLOOKUP(#{caller_irep} & "|" & #{caller_parked}, Registry_StepRows, 2, FALSE))
      entry_row_at = %(VLOOKUP(#{caller_irep} & "|0", Registry_StepRows, 2, FALSE))
      link_formula =
        "=IF(#{callstack_count} = 0, \"\"," \
        " IFERROR(IF(#{caller_parked}=\"\"," \
        " HYPERLINK(\"#'\" & #{sheet_lookup} & \"'!\" & ADDRESS(#{entry_row_at}, #{value_col}, 4, TRUE), \"→ jump to frame entry\")," \
        " HYPERLINK(\"#'\" & #{sheet_lookup} & \"'!\" & ADDRESS(#{step_row_at}, #{value_col}, 4, TRUE), \"→ jump to step\")), \"\"))"
      desc_formula =
        "=IF(#{callstack_count} = 0, " \
        "\"5. No caller — the program ends here. Stop executing.\"," \
        " IFERROR(IF(#{caller_parked}=\"\"," \
        " \"5. Resume at frame entry of sheet irep_\" & #{caller_irep} & \". Click here to jump:\"," \
        " \"5. Resume on step \" & #{caller_parked} & \" of sheet irep_\" & #{caller_irep} & \". Click here to jump:\")," \
        " \"5. Resume on the caller's parked step. Click here to jump:\"))"

      # The shared irep notes column can't track several activations of one
      # irep. _prep clears it on the way IN to a frame; the return path
      # needs the same clear on the way OUT, or the resuming caller's
      # back-link reads the just-returned callee's leftover notes (deeper
      # in the sheet) instead of its own position (parked_at_step). After
      # step 3 deletes the ▶ row the active frame is the caller, so
      # Nav_prep_notes (the active frame's notes range) targets exactly the
      # notes to wipe. With them gone the caller resumes via parked_at_step.
      clear_notes_desc =
        "=IF(#{callstack_count} = 0," \
        " \"4. No caller — nothing to clear.\"," \
        " \"4. Clear the notes column of the sheet you're returning to —" \
        " they belong to the call that just returned:\")"
      clear_notes_link =
        "=IF(#{callstack_count} = 0, \"\"," \
        " HYPERLINK(\"#Nav_prep_notes\", \"→ select Notes to delete\"))"

      vmstack_link = %{=HYPERLINK("#VMStack_returning", "→ select Returning cells")}

      <<~STEPS.strip
        #{step1}
        2. Switch to VMStack. Copy the Returning column (gray, formula-driven) into the Editable column (yellow) for the entire stack.\t\t#{vmstack_link}
        3. #{unwind}\t\t{{NAV_CS_ACTIVE_CELLS}}
        #{clear_notes_desc}\t#{clear_notes_link}
        #{desc_formula}\t#{link_formula}
      STEPS
    end
  end
end
