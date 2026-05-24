module Opcodes
  class Exec < Opcode
    handles "EXEC"
    description "Execute the body of a class/module definition: enter the irep at index `b` with `self` set to R[a] (the class/module just opened by CLASS/MODULE). The frame's return value goes back into R[a]."

    def render
      next_step = step_number ? step_number + 1 : "(this step + 1)"
      dest = args[0]
      a_n = dest.sub(/^R/, "")

      child_label = child_irep_name(args[1]) || args[1].to_s

      # Anchor on the caller = the deepest *ready* frame (every frame is
      # marked ready via _prep before it runs, so the new frame is the
      # only not-ready one). MAX over the hidden `CallStack_ready_fid`
      # helper column yields the caller and stays correct after the new
      # frame_id is typed — immune to step ordering, non-circular on the
      # irep sheet, classic single-range MAX (no MAXIFS #NAME?, no
      # array/@-injection).
      #
      # New frame_id sources from `CallStack_next_frame_id` — a monotonic
      # counter. See send_ritual.rb for why anchoring on live frames is
      # wrong (frame_id reuse breaks closures via env_<frame_id> collision).
      caller_fid = "MAX(CallStack_ready_fid)"
      caller_row = "MATCH(#{caller_fid}, CallStack_frame_id, 0)"

      new_frame_id = "=CallStack_next_frame_id"
      new_base = "=INDEX(CallStack_base, #{caller_row}) + #{a_n}*8"

      child_key = child_label.to_s.gsub('"', '""')
      child_irep = %{"#{child_key}"}
      sheet_lookup = %{VLOOKUP(#{child_irep}, Registry_IREPs, 2, FALSE)}
      entry_row = %{VLOOKUP(#{child_irep} & "|0", Registry_StepRows, 2, FALSE)}
      value_col = %{VLOOKUP(#{child_irep}, Registry_IREPs, 6, FALSE)}
      resume_link = %{=IFERROR(HYPERLINK("#'" & #{sheet_lookup} & "'!" & ADDRESS(#{entry_row}, #{value_col}, 4, TRUE), "→ " & #{sheet_lookup}), "(child irep not found)")}
      vmstack_link = %{=HYPERLINK("#VMStack_returning", "→ select Returning cells")}

      <<~STEPS.strip
        1. Switch to CallStack and set these on the row marked ▶:\t\t{{SELECT_VALUES}}\t{{NAV_CS_PARKED}}\t#{next_step}\t\t#{dest}
        1a. parked_at_step (column E):\t#{next_step}\t{{NAV_CS_PARKED}}
        1b. return_into_reg (column G):\t#{dest}\t{{NAV_CS_RETURN}}
        2. Switch to VMStack. Copy the Returning column (gray, formula-driven) into the Editable column (yellow) for the entire stack. This commits your pending edits.\t\t#{vmstack_link}
        3. Switch back to CallStack. Append a new row at the bottom with these values:\t\t{{SELECT_VALUES}}\t{{NAV_CS_NEXT}}\t#{new_frame_id}\t#{child_label}\t#{new_base}\t\t\t#{dest}
        4. frame_id (from NextFrameId counter — type this number):\t#{new_frame_id}\t{{NAV_CS_NEXT_B}}
        5. irep:\t#{child_label}\t{{NAV_CS_NEXT_C}}
        6. base_offset (last ready frame's base + #{a_n}*8 — type this number):\t#{new_base}\t{{NAV_CS_NEXT_D}}
        7. parked_at_step: clear this cell — it must stay empty (this becomes the active frame).\t\t{{NAV_CS_NEXT_E}}
        8. proc_id: leave blank — class/module body frames have no Proc obj_id on heap.\t\t{{NAV_CS_NEXT_F}}
        9. return_into_reg:\t#{dest}\t{{NAV_CS_NEXT_G}}
        10. Increment NextFrameId on CallStack (paste as VALUE):\t=CallStack_next_frame_id + 1\t{{NAV_NEXT_FID}}
        11. Click the link on the right to jump to the `#{child_label}` sheet. Begin at step 0 (frame entry).\t#{resume_link}
      STEPS
    end
  end
end
