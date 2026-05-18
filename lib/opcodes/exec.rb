module Opcodes
  class Exec < Opcode
    handles "EXEC"
    description "Execute the body of a class/module definition: enter the irep at index `b` with `self` set to R[a] (the class/module just opened by CLASS/MODULE). The frame's return value goes back into R[a]."

    def render
      next_step = step_number ? step_number + 1 : "(this step + 1)"
      dest = args[0]
      a_n = dest.sub(/^R/, "")

      child_label = child_irep_name(args[1]) || args[1].to_s

      # Anchor the new frame on the caller = the active (max-frame_id) row
      # at push time. MATCH(irep, ..., 0) (first same-irep frame) broke
      # recursion/repeat. These cells live on the irep sheet so MAX is
      # non-circular here; the user enters the resulting number into the
      # new CallStack row.
      caller_match = "MATCH(MAX(CallStack_frame_id), CallStack_frame_id, 0)"
      caller_frame_id = "INDEX(CallStack_frame_id, #{caller_match})"
      caller_base = "INDEX(CallStack_base, #{caller_match})"

      new_frame_id = "=#{caller_frame_id} + 1"
      new_base = "=#{caller_base} + #{a_n}*8"

      child_key = child_label.to_s.gsub('"', '""')
      child_irep = %{"#{child_key}"}
      sheet_lookup = %{VLOOKUP(#{child_irep}, Registry_IREPs, 2, FALSE)}
      entry_row = %{VLOOKUP(#{child_irep} & "|0", Registry_StepRows, 2, FALSE)}
      value_col = %{VLOOKUP(#{child_irep}, Registry_IREPs, 6, FALSE)}
      resume_link = %{=IFERROR(HYPERLINK("#'" & #{sheet_lookup} & "'!" & ADDRESS(#{entry_row}, #{value_col}, 4, TRUE), "→ " & #{sheet_lookup}), "(child irep not found)")}
      vmstack_link = %{=HYPERLINK("#VMStack_returning", "→ select Returning cells")}

      <<~STEPS.strip
        1. Switch to CallStack and set these on the row marked ▶:\t\t{{SELECT_VALUES}}\t{{NAV_CS_PARKED}}\t#{next_step}\t#{dest}
        1a. parked_at_step (column E):\t#{next_step}\t{{NAV_CS_PARKED}}
        1b. return_into_reg (column F):\t#{dest}\t{{NAV_CS_RETURN}}
        2. Switch to VMStack. Copy the Returning column (gray, formula-driven) into the Editable column (yellow) for the entire stack. This commits your pending edits.\t\t#{vmstack_link}
        3. Switch back to CallStack. Append a new row at the bottom with these values:\t\t{{SELECT_VALUES}}\t{{NAV_CS_NEXT}}\t#{new_frame_id}\t#{child_label}\t#{new_base}\t\t#{dest}
        4. frame_id:\t#{new_frame_id}\t{{NAV_CS_NEXT_B}}
        5. irep:\t#{child_label}\t{{NAV_CS_NEXT_C}}
        6. base_offset:\t#{new_base}\t{{NAV_CS_NEXT_D}}
        7. parked_at_step: clear this cell — it must stay empty (this becomes the active frame).\t\t{{NAV_CS_NEXT_E}}
        8. return_into_reg:\t#{dest}\t{{NAV_CS_NEXT_F}}
        9. Click the link on the right to jump to the `#{child_label}` sheet. Begin at step 0 (frame entry).\t#{resume_link}
      STEPS
    end
  end
end
