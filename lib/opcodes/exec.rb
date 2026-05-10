module Opcodes
  class Exec < Opcode
    handles "EXEC"
    description "Execute the body of a class/module definition: enter the irep at index `b` with `self` set to R[a] (the class/module just opened by CLASS/MODULE). The frame's return value goes back into R[a]."

    def render
      next_step = step_number ? step_number + 1 : "(this step + 1)"
      dest = args[0]
      a_n = dest.sub(/^R/, "")

      child_label = child_irep_name(args[1]) || args[1].to_s

      caller_irep = irep_name.to_s.gsub('"', '""')
      caller_match = %{MATCH("#{caller_irep}", CallStack_irep, 0)}
      caller_frame_id = "INDEX(CallStack_frame_id, #{caller_match})"
      caller_base = "INDEX(CallStack_base, #{caller_match})"

      new_frame_id = "=#{caller_frame_id} + 1"
      new_base = "=#{caller_base} + #{a_n}*8"

      sheet_name = "irep_#{child_label}"
      resume_link = %{=HYPERLINK("#'#{sheet_name}'!A1", "→ #{sheet_name}")}
      vmstack_link = %{=HYPERLINK("#VMStack_returning", "→ select Returning cells")}

      <<~STEPS.strip
        1. On CallStack, in the row marked ▶ (column A), set parked_at_step:\t#{next_step}\t{{NAV_CS_PARKED}}
        2. In the same row, set return_into_reg:\t#{dest}\t{{NAV_CS_RETURN}}
        3. Switch to VMStack. Copy the Returning column (gray, formula-driven) into the Editable column (yellow) for the entire stack. This commits your pending edits.\t\t#{vmstack_link}
        4. Switch back to CallStack. Append a new row at the bottom with these values:\t\t{{SELECT_VALUES}}\t{{NAV_CS_NEXT}}\t#{new_frame_id}\t#{child_label}\t#{new_base}\t\t#{dest}
        5. frame_id:\t#{new_frame_id}\t{{NAV_CS_NEXT_B}}
        6. irep:\t#{child_label}\t{{NAV_CS_NEXT_C}}
        7. base_offset:\t#{new_base}\t{{NAV_CS_NEXT_D}}
        8. parked_at_step: leave empty (this becomes the active frame)
        9. return_into_reg:\t#{dest}\t{{NAV_CS_NEXT_F}}
        10. Click the link on the right to jump to the `#{child_label}` sheet. Begin at step 0 (frame entry).\t#{resume_link}
      STEPS
    end
  end
end
