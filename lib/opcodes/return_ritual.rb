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
        lines << skip("#{step}. Already in R0 (returning `self`).")
      elsif return_value
        lines << set("#{step}. Set R0 to:", return_value, link: "{{NAV_REG:R0}}")
      else
        lines << set("#{step}. Set R0 to the return value.", "", link: "{{NAV_REG:R0}}")
      end
      step += 1

      vmstack_link = %{=HYPERLINK("#VMStack_returning", "→ select Returning cells")}
      lines << sync("#{step}. Switch to VMStack. Copy the Returning column (gray, formula-driven) into the Editable column (yellow) for the entire stack.", value: "", link: vmstack_link)
      step += 1

      env_lines, step = build_env_snapshot_lines(start_step: step)
      lines.concat(env_lines)

      # `:normal` unwind deletes one cell-row (the active ▶) — a red delete.
      # The `:break` / `:return_blk` variants walk up and clear a *range* of
      # frames; the baseline classified that prose as a plain blue step, not a
      # single-cell delete, so keep them blue to preserve the resolved color.
      if kind == :normal
        lines << del("#{step}. #{unwind}", link: "{{NAV_CS_ACTIVE_CELLS}}", value: "")
      else
        lines << set("#{step}. #{unwind}", "", link: "{{NAV_CS_ACTIVE_CELLS}}")
      end
      step += 1

      callstack_count = "COUNTA(CallStack_irep)"

      # Bank the notes the clear below is about to remove, so the step counter
      # stays monotonic across the return. COUNTA(Nav_prep_notes) is the live
      # count of the sheet we're returning to (the frame just popped, for
      # recursion; the resuming caller's stale notes otherwise); 0 when the
      # stack is empty (return from main — nothing to clear). Single blue SET,
      # before the red clear, so each row is one step type. Only when
      # segmenting — non-segmented workbooks are byte-identical to before.
      if segment_steps.positive?
        lines << set("#{step}. Add the returning call's notes to the step counter (so the segment count stays correct), then clear them below.",
                     "=Step_accumulator + IF(#{callstack_count}=0, 0, COUNTA(Nav_prep_notes))",
                     link: %{=HYPERLINK("#Step_accumulator", "→ Step counter cell")})
        step += 1
      end

      # Clearing the caller's stale notes is the last RETURN step. There is
      # NO explicit "resume → jump to caller" step: once the ▶ row is deleted
      # the caller becomes the active frame, and the top-of-sheet "back to
      # active frame" link routes there (or shows "🎉 You're done!" when the
      # stack is empty). The terminal "Stop executing." cue is the program's
      # STOP step. The auto-executor navigates the same way, via
      # Nav_back_active_frame — not a per-step hyperlink. (Clearing notes
      # still matters: the shared irep notes can't track several activations,
      # so a resuming caller's back-link must not read the just-returned
      # callee's leftover notes — see test_return_clears_caller_notes.)
      clear_notes_step = step
      clear_notes_desc =
        "=IF(#{callstack_count} = 0," \
        " \"#{clear_notes_step}. No caller — nothing to clear.\"," \
        " \"#{clear_notes_step}. Clear the notes column of the sheet you're returning to —" \
        " they belong to the call that just returned:\")"
      clear_notes_link =
        "=IF(#{callstack_count} = 0, \"\"," \
        " HYPERLINK(\"#Nav_prep_notes\", \"→ select Notes to delete\"))"
      lines << del(clear_notes_desc, link: clear_notes_link, value: "")

      lines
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
      # scrolls past the snapshot rows on the same RETURN block. This is a
      # decide/no-op row (the IF resolves to exactly one sentence the user
      # reads, then they either continue or jump past the slots), so it is a
      # purple skip.
      lines << skip(check_desc)
      step += 1

      slots.each_with_index do |slot, i|
        key = "slot_#{slot}"
        value_formula = "=Editable_R#{slot}"
        header = i.zero? ? "On ObjectHeap, in the first empty row, set the following values:" : "On the next empty row of ObjectHeap, set the following values:"
        lines << skip("#{step}. #{header}", helpers: ["{{SELECT_VALUES}}", "{{NAV_HEAP_NEXT}}", env_id, key, value_formula, "Env"])
        lines << set("#{step}a. In column A (obj_id), type:", env_id, link: "{{NAV_HEAP_NEXT_A}}")
        lines << set("#{step}b. In column B (key), type:", key, link: "{{NAV_HEAP_LAST_B:#{env_id_expr}}}")
        lines << set("#{step}c. In column C (value), type the current value of R#{slot} (paste as value — formula must not survive):", value_formula, link: "{{NAV_HEAP_LAST_C:#{env_id_expr}}}")
        lines << set("#{step}d. In column D (class), type:", "Env", link: "{{NAV_HEAP_LAST_D:#{env_id_expr}}}")
        step += 1
      end

      [lines, step]
    end
  end
end
