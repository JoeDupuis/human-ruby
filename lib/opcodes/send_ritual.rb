module Opcodes
  module SendRitual
    def send_ritual(receiver_kind:, dest:, method_sym:, arg_phrase:, with_block: false)
      send_ritual_body(receiver_kind: receiver_kind, dest: dest, method_sym: method_sym, arg_phrase: arg_phrase, start_step: 1)
    end

    # Returns the SEND ritual sub-step lines (no header) starting from the
    # given step number. Use this when stitching the ritual after other
    # steps (e.g. allocation in `:new`) that already share the same step
    # counter.
    def send_ritual_body(receiver_kind:, dest:, method_sym:, arg_phrase:, with_block: false, start_step: 1)
      next_step = step_number ? step_number + 1 : "(this step + 1)"
      a = a_index_for(dest)
      irep_lookup = build_irep_lookup(receiver_kind, dest, method_sym)
      # New-frame anchor for the *base* lookup: the caller is the deepest
      # *ready* frame. Every frame is marked ready (via the _prep sheet)
      # before it runs, so at SEND time the caller is ready and the
      # brand-new frame is the only not-ready one. `CallStack_ready_fid`
      # is a hidden helper column (= frame_id where ready, else ""), so
      # MAX over it yields the caller's frame_id and STAYS correct after
      # the new frame_id is typed (the new frame isn't ready yet →
      # excluded) — immune to step ordering. Non-circular on the irep
      # sheet; classic single-range MAX (no MAXIFS — openpyxl omits the
      # _xlfn. prefix → #NAME?; no array/@-injection).
      #
      # New frame_id sources from `CallStack_next_frame_id` — a monotonic
      # counter cell, not `MAX(live) + 1`. Anchoring on live frames reuses
      # ids after a pop, so two consecutive calls to the same method land
      # on the same frame_id; `proc_<frame_id>_<step>` and `env_<frame_id>`
      # then collide on ObjectHeap and the idempotent-skip CF makes the
      # user reuse the previous invocation's proc/env. Closures break.
      caller_fid = "MAX(CallStack_ready_fid)"
      caller_row = "MATCH(#{caller_fid}, CallStack_frame_id, 0)"
      new_frame_id_expr = "CallStack_next_frame_id"
      cs_caller_base = "INDEX(CallStack_base, #{caller_row})"

      arity_n, arity_nk = arg_phrase[:arity]

      lines = []
      step = start_step
      # Segmentation: snapshot the step counter before pushing the frame. The
      # entered frame's _prep compares Step_accumulator to this snapshot to bank
      # (once) the stale notes it clears on recursion entry, keeping the segment
      # step count monotonic. Off → nothing (non-segmented workbooks unchanged).
      if segment_steps.positive?
        lines << set("#{step}. Snapshot the step counter for this call (segment bookkeeping):", "=Step_accumulator", link: %{=HYPERLINK("#Step_acc_snapshot", "→ snapshot cell")})
        step += 1
      end
      if %i[self super].include?(receiver_kind)
        # mruby's OP_SSEND/SSEND0/SSENDB/SUPER all run `regs[a] = regs[0]`
        # before dispatching: the receiver slot R[a] (which the callee's R0
        # aliases via base_offset) must be seeded with `self`. Without this
        # step the callee frame's R0 holds whatever junk was in R[a], so any
        # use of `self` inside the callee — ivars, self-sends, recursion —
        # reads garbage.
        lines << set("#{step}. Set #{dest} to `self` (the receiver — copy R0):", "=Editable_R0", link: "{{NAV_REG:#{dest}}}")
        step += 1
      end
      # Helper cells laid out to match the ▶ row's E (parked_at), F
      # (proc_id, left blank — main has none), G (return_into) so a
      # paste covers E:G without writing into F. Without the blank, the
      # second helper landed in F (proc_id) instead of G (return_into).
      lines << skip("#{step}. Switch to CallStack and set these on the row marked ▶:", helpers: ["{{SELECT_VALUES}}", "{{NAV_CS_PARKED}}", next_step.to_s, "", dest])
      lines << set("#{step}a. parked_at_step (column E):", next_step.to_s, link: "{{NAV_CS_PARKED}}")
      lines << set("#{step}b. return_into_reg (column G):", dest, link: "{{NAV_CS_RETURN}}")
      step += 1

      pack_lines, step = build_kwarg_pack_lines(step, dest, arity_n, arity_nk, new_frame_id_expr)
      lines.concat(pack_lines)

      vmstack_link = %{=HYPERLINK("#VMStack_returning", "→ select Returning cells")}
      lines << sync("#{step}. Switch to VMStack. Copy the Returning column (gray, formula-driven) into the Editable column (yellow) for the entire stack. This commits your pending edits.", value: "", link: vmstack_link)
      step += 1
      # Inline helper cells laid out to match CallStack columns B..G:
      #   B frame_id | C irep | D base | E parked(blank) | F proc_id |
      #   G return_into
      # SELECT_VALUES will highlight the full B..G range so a single paste
      # fills the new row in one shot. Qualify Editable_R<n> with the
      # irep sheet name — sheet-scoped names don't resolve when the
      # formula is pasted into CallStack.
      qual_for_inline = qualified_editable_ref
      cs_proc_id_inline =
        if receiver_kind == :block || method_sym.to_s == ":call"
          "=#{qual_for_inline.call(a)}"
        else
          ""
        end
      lines << skip("#{step}. Switch back to CallStack. Append a new row at the bottom with these values:", helpers: ["{{SELECT_VALUES}}", "{{NAV_CS_NEXT}}", "=#{new_frame_id_expr}", irep_lookup, "=#{cs_caller_base} + #{a}*8", "", cs_proc_id_inline, dest])
      step += 1
      lines << set("#{step}. frame_id (from NextFrameId counter — type this number):", "=#{new_frame_id_expr}", link: "{{NAV_CS_NEXT_B}}")
      step += 1
      lines << set("#{step}. irep:", irep_lookup, link: "{{NAV_CS_NEXT_C}}")
      step += 1
      lines << set("#{step}. base_offset (last ready frame's base + #{a}*8 — type this number):", "=#{cs_caller_base} + #{a}*8", link: "{{NAV_CS_NEXT_D}}")
      step += 1
      lines << del("#{step}. parked_at_step: clear this cell — it must stay empty (this becomes the active frame).", link: "{{NAV_CS_NEXT_E}}", value: "")
      step += 1
      # proc_id: for BLKCALL the receiver IS the proc. For SEND :call we
      # also pass the receiver — Proc#call dispatches like BLKCALL, and
      # the new frame's GETUPVAR/SETUPVAR need to know which Proc is
      # running. For other method calls there's no Proc obj_id on heap;
      # leave blank.
      proc_call = method_sym.to_s == ":call"
      proc_id_value =
        if receiver_kind == :block || proc_call
          "=#{qual_for_inline.call(a)}"
        else
          ""
        end
      proc_id_label =
        if receiver_kind == :block
          "proc_id (the receiver in #{dest} is the Proc being called):"
        elsif proc_call
          "proc_id (the receiver in #{dest} is the Proc — assumes it IS a Proc; leave blank if it's a regular object with a `call` method):"
        else
          "proc_id (leave blank — no Proc obj_id for method calls):"
        end
      lines << set("#{step}. #{proc_id_label}", proc_id_value, link: "{{NAV_CS_NEXT_F}}")
      step += 1
      lines << set("#{step}. return_into_reg:", dest, link: "{{NAV_CS_NEXT_G}}")
      # NextFrameId is now advanced by the _prep sheet (between "clear
      # notes" and "set ready"). Doing it here used to orphan the step:
      # step 7 cleared parked_at_step, the new frame became active, and
      # the "back to active frame" link rerouted the user away from the
      # caller's sheet before they hit this final increment. _prep gates
      # frame entry, so the user can't skip the increment.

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
      [
        skip("1. On the next empty row of ObjectHeap, set the following values:", helpers: ["{{SELECT_VALUES}}", "{{NAV_HEAP_NEXT}}", next_obj_id_formula, "(role)", "instance", class_name_lookup]),
        set("1a. In column A (obj_id), type:", next_obj_id_formula, link: "{{NAV_HEAP_NEXT_A}}"),
        set("1b. In column B (key), type:", "(role)", link: %{{{NAV_HEAP_LAST_B:"obj_" & MAX(ObjectHeap_obj_id_num)}}}),
        set("1c. In column C (value), type:", "instance", link: %{{{NAV_HEAP_LAST_C:"obj_" & MAX(ObjectHeap_obj_id_num)}}}),
        set("1d. In column D (class), type:", class_name_lookup, link: %{{{NAV_HEAP_LAST_D:"obj_" & MAX(ObjectHeap_obj_id_num)}}}),
        set("2. Set #{dest} to (the obj_id you just appended above):", current_max_obj_id_formula, link: "{{NAV_REG:#{dest}}}"),
        set("3. Run the class's `initialize` method on the new instance using the SEND ritual against #{dest} (each SETIV inside `initialize` adds one more row to ObjectHeap for that ivar).#{arg_clause}", "")
      ]
    end

    private

    def a_index_for(dest)
      reg_at(dest, 0).sub(/^R/, "")
    end

    def irep_lookup_inner(kind, dest, method_sym)
      reg_a = a_index_for(dest)
      key_lit = method_sym.to_s.gsub('"', '""')
      # Qualify Editable_R<n> with the irep sheet name. Editable_R<n> is
      # sheet-scoped, and this formula is pasted into helper cells that
      # then get bulk-copied into the new CallStack row — without the
      # sheet prefix the reference doesn't resolve on CallStack and the
      # whole IFERROR chain falls through to the not-found string.
      qual = qualified_editable_ref

      # BLKCALL: R[a] holds a Proc obj_id; its irep lives in the Proc's
      # heap `irep` row. No class-chain walk — a Proc dispatches straight
      # to its own body.
      if kind == :block
        recv = qual.call(reg_a)
        return [recv, %{INDEX(ObjectHeap_value, MATCH(#{recv} & "|irep", ObjectHeap_lookup_key, 0))}]
      end

      receiver = case kind
                 when :self then qual.call(0)
                 when :explicit then qual.call(reg_a)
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

      # Primitive fallback: receivers that aren't heap-resident (Integer
      # literals, Strings, Symbols, etc.) have no row in ObjectHeap_obj_id,
      # so via_class fails on the inner MATCH. Infer the class name from
      # the value's spreadsheet type and look the method up on that class
      # — `obj_Integer | :times`, etc., seeded by stitch_core_methods.
      prim_class_name = primitive_class_name_expr(receiver)
      prim_class_obj_id = "INDEX(ObjectHeap_obj_id, MATCH(\"Class|name|\" & #{prim_class_name}, ObjectHeap_class_key_value, 0))"
      via_primitive = "INDEX(ObjectHeap_value, MATCH(#{prim_class_obj_id} & \"|#{key_lit}\", ObjectHeap_lookup_key, 0))"

      combined = "IFERROR(#{direct}, IFERROR(#{via_class}, #{via_primitive}))"

      # Proc#call: `foo.call` compiles to a plain SEND :call, not BLKCALL.
      # Procs have no `:call` method row on heap, so the lookups above
      # fail. If the receiver is a Proc (has an `|irep` row), use that
      # irep directly — same dispatch as BLKCALL.
      if method_sym.to_s == ":call"
        proc_irep = "INDEX(ObjectHeap_value, MATCH(#{receiver} & \"|irep\", ObjectHeap_lookup_key, 0))"
        combined = "IFERROR(#{proc_irep}, #{combined})"
      end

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

    # Spreadsheet expression that returns the Ruby class name for a
    # non-heap (primitive) receiver. The class returned must match the
    # `Class|name|<name>` seed we lay on ObjectHeap so the third arm of
    # the SEND lookup chain can find the method.
    def primitive_class_name_expr(receiver)
      r = receiver
      n = %{IFERROR(VALUE(#{r}&""), "")}
      %{IF(LEFT(#{r}&"",1)=":","Symbol",IF(ISNUMBER(#{n}),IF(INT(#{n})=#{n},"Integer","Float"),IF(#{r}="nil","NilClass",IF(#{r}="true","TrueClass",IF(#{r}="false","FalseClass","String")))))}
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
        lines << skip("#{step}. #{header}", helpers: ["{{SELECT_VALUES}}", "{{NAV_HEAP_NEXT}}", obj_id_formula, "=Editable_R#{key_reg}", "=Editable_R#{val_reg}"])
        lines << set("#{step}a. In column A (obj_id), type:", obj_id_formula, link: "{{NAV_HEAP_NEXT_A}}")
        lines << set("#{step}b. In column B (key), type:", "=Editable_R#{key_reg}", link: "{{NAV_HEAP_LAST_B:#{kw_expr}}}")
        lines << set("#{step}c. In column C (value), type:", "=Editable_R#{val_reg}", link: "{{NAV_HEAP_LAST_C:#{kw_expr}}}")
        step += 1
      end
      (first_pair_reg..last_pair_reg).each do |reg|
        lines << del("#{step}. Clear R#{reg}.", link: "{{NAV_REG:R#{reg}}}", value: "")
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
