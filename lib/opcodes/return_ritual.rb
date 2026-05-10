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

      step2 =
        if value_already_in_r0
          "2. Already in R0 (returning `self`)."
        elsif return_value
          "2. Copy this into R0:\t#{return_value}"
        else
          "2. Copy the return value into R0."
        end

      intro = case kind
              when :return_blk
                "1. Return from the enclosing method back to its caller."
              when :break
                "1. Break out of the block and return from the method that yielded into it."
              else
                "1. Return from this frame back to its caller."
              end

      callstack_count = "COUNTA(CallStack_irep)"
      # Step 5 is read AFTER step 4 deletes the ▶ row, so the active frame on
      # CallStack at that moment IS the caller. Use MAX(frame_id) as the caller
      # id, falling back to LARGE(...,2) if step 5 is peeked at before step 4.
      caller_id = "IFERROR(MAX(CallStack_frame_id), 0)"
      caller_match = "MATCH(#{caller_id}, CallStack_frame_id, 0)"
      caller_irep = "INDEX(CallStack_irep, #{caller_match})"
      caller_parked = "INDEX(CallStack_parked_at, #{caller_match})"
      sheet_lookup = "VLOOKUP(#{caller_irep}, Registry_IREPs, 2, FALSE)"
      step_row_at = %(VLOOKUP(#{caller_irep} & "|" & #{caller_parked}, Registry_StepRows, 2, FALSE))
      entry_row_at = %(VLOOKUP(#{caller_irep} & "|0", Registry_StepRows, 2, FALSE))
      link_formula =
        "=IF(#{callstack_count} = 0, \"\"," \
        " IFERROR(IF(#{caller_parked}=\"\"," \
        " HYPERLINK(\"#'\" & #{sheet_lookup} & \"'!\" & ADDRESS(#{entry_row_at}, 1, 4, TRUE), \"→ jump to frame entry\")," \
        " HYPERLINK(\"#'\" & #{sheet_lookup} & \"'!\" & ADDRESS(#{step_row_at}, 1, 4, TRUE), \"→ jump to step\")), \"\"))"
      desc_formula =
        "=IF(#{callstack_count} = 0, " \
        "\"5. No caller — the program ends here. Stop executing.\"," \
        " IFERROR(IF(#{caller_parked}=\"\"," \
        " \"5. Resume at frame entry of sheet irep_\" & #{caller_irep} & \". Click here to jump:\"," \
        " \"5. Resume on step \" & #{caller_parked} & \" of sheet irep_\" & #{caller_irep} & \". Click here to jump:\")," \
        " \"5. Resume on the caller's parked step. Click here to jump:\"))"

      vmstack_link = %{=HYPERLINK("#VMStack_returning", "→ select Returning cells")}

      <<~STEPS.strip
        #{intro}
        #{step2}
        3. Switch to VMStack. Copy the Returning column (gray, formula-driven) into the Editable column (yellow) for the entire stack.\t\t#{vmstack_link}
        4. #{unwind}
        #{desc_formula}\t#{link_formula}
      STEPS
    end
  end
end
