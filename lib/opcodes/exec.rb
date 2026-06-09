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

      vmstack_link = %{=HYPERLINK("#VMStack_returning", "→ select Returning cells")}

      # No explicit "jump to the child sheet" step: once the new frame's row
      # is written (parked_at cleared → it becomes the active frame), the
      # top-of-sheet "back to active frame" link routes there (via _prep,
      # which advances NextFrameId and marks the frame ready). This mirrors
      # the SEND ritual, which likewise ends without a jump step and relies
      # on that link. The auto-executor navigates the same way, via
      # Nav_back_active_frame — not a per-step hyperlink.
      [
        skip("1. Switch to CallStack and set these on the row marked ▶:", helpers: ["{{SELECT_VALUES}}", "{{NAV_CS_PARKED}}", next_step.to_s, "", dest]),
        set("1a. parked_at_step (column E):", next_step.to_s, link: "{{NAV_CS_PARKED}}"),
        set("1b. return_into_reg (column G):", dest, link: "{{NAV_CS_RETURN}}"),
        sync("2. Switch to VMStack. Copy the Returning column (gray, formula-driven) into the Editable column (yellow) for the entire stack. This commits your pending edits.", value: "", link: vmstack_link),
        skip("3. Switch back to CallStack. Append a new row at the bottom with these values:", helpers: ["{{SELECT_VALUES}}", "{{NAV_CS_NEXT}}", new_frame_id, child_label, new_base, "", "", dest]),
        set("4. frame_id (from NextFrameId counter — type this number):", new_frame_id, link: "{{NAV_CS_NEXT_B}}"),
        set("5. irep:", child_label, link: "{{NAV_CS_NEXT_C}}"),
        set("6. base_offset (last ready frame's base + #{a_n}*8 — type this number):", new_base, link: "{{NAV_CS_NEXT_D}}"),
        del("7. parked_at_step: clear this cell — it must stay empty (this becomes the active frame).", link: "{{NAV_CS_NEXT_E}}", value: ""),
        del("8. proc_id: leave blank — class/module body frames have no Proc obj_id on heap.", link: "{{NAV_CS_NEXT_F}}", value: ""),
        set("9. return_into_reg:", dest, link: "{{NAV_CS_NEXT_G}}")
      ]
    end
  end
end
