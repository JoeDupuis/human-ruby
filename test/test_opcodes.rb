require "minitest/autorun"
require "opcodes/base"
Dir[File.join(File.expand_path("../lib/opcodes", __dir__), "*.rb")].each do |f|
  require f unless f.end_with?("base.rb")
end

class TestOpcodes < Minitest::Test
  def render(op, args)
    klass = Opcodes::REGISTRY.fetch(op)
    klass.new(op: op, args: args).render
  end

  def render_with_context(op, args, context)
    klass = Opcodes::REGISTRY.fetch(op)
    klass.new({ op: op, args: args }, context).render
  end

  # Flatten a structured Substep array back into the legacy tab/newline blob
  # (desc \t value \t link \t paste...) so content assertions can match the
  # exact emitted text. Trailing empty fields are trimmed, mirroring how the
  # legacy String body was built.
  #
  # A :skip carries NO primary link (s.link is always ""), but may carry helper
  # cells in s.paste (e.g. a group header's {{SELECT_VALUES}} bulk shortcut).
  # The generator's _emit_structured_row writes those helpers starting at the
  # link column (raw_paste = paste, no empty-link prepend) when {{SELECT_VALUES}}
  # leads, so the on-disk layout is desc \t value \t {{SELECT_VALUES}} \t ... —
  # byte-identical to the legacy set(link: "{{SELECT_VALUES}}") shape. Mirror
  # that here so the empty s.link doesn't inject a spurious blank column.
  def body_blob(steps)
    steps.map do |s|
      head = s.link.empty? ? [s.desc, s.value] : [s.desc, s.value, s.link]
      parts = [*head, *s.paste]
      parts.pop while parts.length > 1 && parts.last == ""
      parts.join("\t")
    end.join("\n")
  end

  # Asserts a single structured Set substep: the declared type drives col A
  # (a literal glyph for a static Set — no formula), desc/value/link as given.
  def assert_set(steps, dest:, value:)
    assert_equal 1, steps.length
    s = steps.first
    assert_equal :set, s.type
    assert_equal "Set #{dest} to:", s.desc
    assert_equal value, s.value
    assert_equal "{{NAV_REG:#{dest}}}", s.link
    assert_equal "✎ SET", s.col_a
  end

  def test_loadi_8
    assert_set render("LOADI8", ["R3", "123"]), dest: "R3", value: "123"
  end

  def test_loadi__1
    assert_set render("LOADI__1", ["R5"]), dest: "R5", value: "-1"
  end

  def test_loadineg
    assert_set render("LOADINEG", ["R5", "42"]), dest: "R5", value: "-42"
  end

  def test_move
    assert_set render("MOVE", ["R3", "R4"]), dest: "R3", value: "=Editable_R4"
  end

  def test_loadself
    assert_set render("LOADSELF", ["R2"]), dest: "R2", value: "=Editable_R0"
  end

  def test_send_no_kwargs
    body = body_blob(render("SEND", ["R5", ":foo", "n=2"]))
    assert_includes body, "parked_at_step (column E):"
    assert_includes body, ":foo"
    assert_includes body, "return_into_reg:"
    assert_includes body, "R5"
  end

  def test_send_ritual_first_step_carries_next_step_value
    body = body_blob(render_with_context("SEND", ["R5", ":foo", "n=0"], { display_num: 7 }))
    parked_line = body.lines.find { |l| l.include?("parked_at_step (column E):") }
    refute_nil parked_line
    parts = parked_line.chomp.split("\t")
    assert_equal 3, parts.length
    assert_equal "8", parts[1]
    assert_equal "{{NAV_CS_PARKED}}", parts[2]
  end

  def test_send_ritual_callstack_append_step_appends_6_paste_cells
    body = body_blob(render("SEND", ["R5", ":foo", "n=0"]))
    append_line = body.lines.find { |l| l.include?("Switch back to CallStack") }
    refute_nil append_line
    parts = append_line.chomp.split("\t")
    # desc, value(empty), SELECT_VALUES, NAV_CS_NEXT,
    # frame_id, irep, base_offset, parked(empty), proc_id(empty), return_into_reg
    assert_equal 10, parts.length
    assert_equal "", parts[1]
    assert_equal "{{SELECT_VALUES}}", parts[2]
    assert_equal "{{NAV_CS_NEXT}}", parts[3]
    # New frame_id sources from the monotonic counter cell, not from the
    # live-frames anchor (which would reuse popped ids and break closures).
    # Base still anchors on the deepest ready frame (correct caller for the
    # arity-arithmetic base shift).
    assert_equal '=CallStack_next_frame_id', parts[4]
    assert_match(/\A=IFERROR/, parts[5])
    assert_equal '=INDEX(CallStack_base, MATCH(MAX(CallStack_ready_fid), CallStack_frame_id, 0)) + 5*8', parts[6]
    assert_equal "", parts[7]   # E parked
    assert_equal "", parts[8]   # F proc_id (blank for plain method call)
    assert_equal "R5", parts[9] # G return_into_reg
  end

  def test_recursive_send_anchors_new_frame_on_caller_row_above
    # The push must source the new frame_id from the monotonic counter
    # (so consecutive calls to the same method don't reuse a popped id and
    # collide on `proc_<frame_id>_<step>` / `env_<frame_id>`). Base still
    # anchors on the deepest *ready* frame — the right caller for the
    # arity-arithmetic base shift.
    %w[SSEND SEND SUPER].each do |op|
      args = op == "SUPER" ? ["R4", "n=0"] : ["R4", ":factorial", "n=1"]
      body = body_blob(render(op, args))
      fid = body.lines.find { |l| l.include?("frame_id (from NextFrameId") }
      base = body.lines.find { |l| l.include?("base_offset (last ready") }
      refute_nil fid, "#{op}: no frame_id step"
      refute_nil base, "#{op}: no base_offset step"
      assert_includes fid, '=CallStack_next_frame_id',
        "#{op}: frame_id must come from the monotonic counter"
      assert_includes base, '=INDEX(CallStack_base, MATCH(MAX(CallStack_ready_fid), CallStack_frame_id, 0)) +',
        "#{op}: base_offset must anchor on the deepest ready frame"
      refute_includes body, 'MATCH("factorial", CallStack_irep, 0)',
        "#{op}: must not first-match the irep for the new frame"
    end
  end

  def test_frame_push_writes_return_into_reg_last
    cs_field_token = /\{\{NAV_CS_NEXT_[A-Z]\}\}/
    {
      "SEND" => ["R5", ":foo", "n=0"],
      "EXEC" => ["R2", "Foo"],
    }.each do |op, args|
      body = body_blob(render(op, args))
      field_lines = body.lines.select { |l| l.match?(cs_field_token) }
      refute_empty field_lines, "#{op}: no CallStack new-frame field writes found"
      last = field_lines.last
      assert_includes last, "{{NAV_CS_NEXT_G}}",
        "#{op}: return_into_reg (column G) must be the LAST CallStack field " \
        "written when pushing a frame. _active_frame_irep_expr() in " \
        "spreadsheet_generator.py treats CallStack_return_into as the " \
        "'frame fully built' marker; reordering the push steps silently " \
        "breaks the back-link."
      assert_includes last, "return_into_reg:"
    end
  end

  def test_send_with_kwargs
    body = body_blob(render("SEND", ["R5", ":foo", "n=1|nk=2"]))
    assert_includes body, "parked_at_step (column E):"
    assert_includes body, ":foo"
  end

  def test_send_zero_args
    body = body_blob(render("SEND", ["R5", ":foo", "n=0"]))
    refute_includes body, "Args:"
    assert_includes body, "parked_at_step (column E):"
  end

  def test_send_ritual_has_no_explicit_callee_jump_substep
    # The explicit "Go to the <callee> sheet and follow its instructions
    # from step 0" sub-step was removed: it duplicated the back button
    # (which targets the just-pushed active frame) and, sitting directly
    # above the post-return "Refresh" step, misled the user into re-entering
    # the callee after returning. Descent is now via the back button.
    body = body_blob(render("SEND", ["R5", ":bar", "n=0"]))
    refute_includes body, "sheet and follow its instructions from step 0"
    refute_includes body, "Click the new row's resume_link to jump"
    # return_into_reg (NAV_CS_NEXT_G) must be the LAST new-row write of
    # the ritual. The NextFrameId increment used to live here as the very
    # last line, but it got orphaned by the back-to-active-frame flow
    # (step 7 clears parked_at_step → new frame active → user routed
    # through _prep before the increment fires). The increment now lives
    # in _prep itself; the ritual ends on return_into_reg.
    new_row_lines = body.lines.select { |l| l.match?(/\{\{NAV_CS_NEXT_[A-Z]\}\}/) }
    refute_empty new_row_lines
    last_new_row_line = new_row_lines.last
    assert_includes last_new_row_line, "return_into_reg:"
    assert_includes last_new_row_line, "{{NAV_CS_NEXT_G}}"
    refute_includes body, "Increment NextFrameId",
      "increment must not live in the SEND ritual — it gets orphaned by the back-link"
    refute_includes body, "{{NAV_NEXT_FID}}",
      "ritual must not navigate to the NextFrameId counter — that's _prep's job"
  end

  def test_exec_ritual_does_not_increment_next_frame_id
    body = body_blob(render("EXEC", ["R2", "Foo"]))
    refute_includes body, "Increment NextFrameId",
      "EXEC must not increment NextFrameId — _prep does it on the new frame"
    refute_includes body, "{{NAV_NEXT_FID}}",
      "EXEC must not navigate to the NextFrameId counter"
    # EXEC has no explicit "jump to the child sheet" step — like SEND, it
    # relies on the top-of-sheet "back to active frame" link once the new
    # frame is the active one. Its last step writes return_into_reg.
    refute_includes body, "jump to the",
      "EXEC must not emit a jump-to-child-sheet step (top-of-sheet link routes there)"
    refute_includes body, "Begin at step 0",
      "EXEC must not spell out frame entry — that's the top-of-sheet link's job"
    assert_includes body, "9. return_into_reg:",
      "EXEC must end at step 9 (return_into_reg)"
  end

  def test_send_packs_kwargs_to_object_heap_when_nk_positive
    # SSEND R1 :bob n=1|nk=2 → caller R2=positional, R3..R6=2 alternating pairs.
    body = body_blob(render("SSEND", ["R1", ":bob", "n=1|nk=2"]))
    assert_includes body, "On ObjectHeap, in the first empty row, set the following values:"
    assert_includes body, "On the next empty row of ObjectHeap, set the following values:"
    assert_includes body, "{{SELECT_VALUES}}\t{{NAV_HEAP_NEXT}}"
    assert_includes body, "a. In column A (obj_id), type:"
    assert_includes body, "b. In column B (key), type:"
    assert_includes body, "c. In column C (value), type:"
    refute_includes body, "pack the 2 keyword pairs"
    # obj_id uses the monotonic counter = the new frame's id
    assert_includes body, '"kwargs_" & (CallStack_next_frame_id)'
    assert_includes body, "=Editable_R3"
    assert_includes body, "=Editable_R6"
    assert_includes body, "Clear R3."
    assert_includes body, "Clear R4."
    assert_includes body, "Clear R5.\t\t{{NAV_REG:R5}}"
    assert_includes body, "Clear R6."
    refute_includes body, "kwarg-pair scratch"
    refute_includes body, "clear R3..R6"

    # Pack + clear must happen BEFORE the VMStack sync (otherwise sync captures stale R3..R6).
    pack_idx = body.index("On ObjectHeap, in the first empty row")
    clear_idx = body.index("Clear R6.")
    sync_idx = body.index("Switch to VMStack")
    refute_nil pack_idx
    refute_nil clear_idx
    refute_nil sync_idx
    assert pack_idx < sync_idx, "kwarg pack must come before VMStack sync"
    assert clear_idx < sync_idx, "register clears must come before VMStack sync"
  end

  def test_send_omits_kwarg_pack_when_nk_zero
    body = body_blob(render("SSEND", ["R1", ":bob", "n=2"]))
    refute_includes body, "Pack the"
    refute_includes body, "kwargs_"
  end

  def test_send_splat
    body = body_blob(render("SEND", ["R5", ":foo", "n=*"]))
    assert_includes body, "parked_at_step (column E):"
    assert_includes body, ":foo"
  end

  def test_ssend
    body = body_blob(render("SSEND", ["R3", ":foo", "n=1"]))
    assert_includes body, ":foo"
    assert_includes body, "Editable_R0"
    assert_includes body, "parked_at_step (column E):"
    assert_includes body, "ObjectHeap_lookup_key"
  end

  def test_ssend_seeds_receiver_register_with_self
    # mruby's OP_SSEND does `regs[a] = regs[0]` before the send; the callee's
    # R0 aliases the caller's R[a], so the ritual must seed R[a] with self.
    body = body_blob(render("SSEND", ["R4", ":factorial", "n=1"]))
    first = body.lines.map(&:rstrip).reject(&:empty?).first
    assert_equal "1. Set R4 to `self` (the receiver — copy R0):\t=Editable_R0\t{{NAV_REG:R4}}", first
    # The CallStack push must now come after the receiver-seed step.
    assert_includes body, "2. Switch to CallStack and set these on the row marked ▶:"
  end

  def test_ssend0_and_ssendb_and_super_seed_receiver_register
    %w[SSEND0 SSENDB].each do |op|
      args = op == "SSEND0" ? ["R4", ":foo"] : ["R4", ":foo", "n=1"]
      body = body_blob(render(op, args))
      assert_includes body, "1. Set R4 to `self` (the receiver — copy R0):\t=Editable_R0\t{{NAV_REG:R4}}",
                      "#{op} must seed R[a] with self"
    end
    body = body_blob(render("SUPER", ["R4", "n=1"]))
    assert_includes body, "1. Set R4 to `self` (the receiver — copy R0):\t=Editable_R0\t{{NAV_REG:R4}}"
  end

  def test_explicit_send_does_not_seed_receiver_from_self
    # SEND's receiver is already in R[a] from prior bytecode — mruby does NOT
    # copy self, so the ritual must not add the seed step.
    body = body_blob(render("SEND", ["R4", ":foo", "n=1"]))
    refute_includes body, "to `self` (the receiver — copy R0)"
    first = body.lines.map(&:rstrip).reject(&:empty?).first
    assert_includes first, "1. Switch to CallStack"
  end

  def test_string_renders_pool_formula_by_default
    steps = render("STRING", ["R4", "L[0]"])
    assert_equal 1, steps.length
    s = steps.first
    assert_equal :set, s.type
    assert_equal "Set R4 to:", s.desc
    assert_equal "=Pool_L0", s.value
    assert_equal "{{NAV_REG:R4}}", s.link
    assert_equal "✎ SET", s.col_a
  end

  def test_string_renders_clear_when_pool_entry_is_empty
    steps = render_with_context("STRING", ["R5", "L[1]"], { pool: ["infinite + ", ""] })
    assert_equal 1, steps.length
    s = steps.first
    assert_equal :del, s.type
    assert_equal "Clear R5.", s.desc
    assert_equal "", s.value
    assert_equal "{{NAV_REG:R5}}", s.link
    assert_equal "✕ DEL", s.col_a
  end

  def test_string_renders_formula_when_pool_entry_is_non_empty
    steps = render_with_context("STRING", ["R4", "L[0]"], { pool: ["infinite + ", ""] })
    assert_equal 1, steps.length
    s = steps.first
    assert_equal :set, s.type
    assert_equal "Set R4 to:", s.desc
    assert_equal "=Pool_L0", s.value
    assert_equal "{{NAV_REG:R4}}", s.link
  end

  def test_setiv
    steps = render("SETIV", ["@lol", "R3"])
    # Step 1 is the "already exists at <addr> / continue ↓" DECISION row — a
    # no-op for the worker (they read it, then either jump to the existing cell
    # or fall through). It MUST be a purple Skip (col A "• SKIP", no link, no
    # value), matching the pre-migration baseline where classify_op_fill painted
    # this NAV/decision row purple. Declaring it a blue Set was a color
    # regression; this assertion locks it shut.
    step1 = steps.first
    assert_equal :skip, step1.type, "SETIV step 1 (already-exists decision) is a purple Skip"
    assert_equal "• SKIP", step1.col_a
    assert_equal "", step1.link, "a Skip carries no primary link"
    assert_equal "", step1.value, "the decision row has no value cell"
    assert_includes step1.desc, "already exists at"
    assert_includes step1.desc, "continue with the next sub-step"

    # The "...set the following values:" group header is a purple Skip carrying
    # the {{SELECT_VALUES}} shortcut in its HELPER cells (not the empty Link
    # column); the per-column writes (2a–2d) are blue Sets.
    headers, rest = steps.partition { |s| s.desc.include?("set the following values:") }
    writes = rest.reject { |s| s.type == :skip }
    assert writes.all? { |s| s.type == :set }, "every per-column SETIV write is a Set"
    assert headers.any?, "SETIV emits a group header"
    assert headers.all? { |s| s.type == :skip && s.link == "" && s.paste.first == "{{SELECT_VALUES}}" },
           "SETIV group header is a purple Skip with an empty link and the {{SELECT_VALUES}} shortcut in helpers"
    blob = steps.map { |s| [s.desc, s.value, s.link, *s.paste].join("\t") }.join("\n")
    assert_includes blob, "@lol"
    assert_includes blob, "ObjectHeap"
    assert_includes blob, "Editable_R3"
  end

  def test_getiv
    steps = render("GETIV", ["R2", "@lol"])
    assert_equal 1, steps.length
    s = steps.first
    assert_equal :set, s.type
    assert_equal "Set R2 to (the value of @lol on `self`):", s.desc
    assert_includes s.value, "@lol"
    assert_includes s.value, "Editable_R0"
    assert_equal "{{NAV_REG:R2}}", s.link
  end

  def test_alias_colonizes_both_args
    steps = render("ALIAS", [":new_name", "old_name"])
    assert_equal 1, steps.length
    assert_equal :set, steps.first.type
    body = body_blob(steps)
    assert_includes body, ":new_name"
    assert_includes body, ":old_name"
  end

  def test_array_two_arg_form
    steps = render("ARRAY", ["R5", "3"])
    assert_equal :set, steps.first.type
    assert_includes body_blob(steps), "R5 through R7"
  end

  def test_array_three_arg_form
    steps = render("ARRAY", ["R3", "R5", "2"])
    body = body_blob(steps)
    assert_includes body, "R5 through R6"
    assert_includes body, "Set R3 to that Array"
  end

  def test_array_packs_to_object_heap_when_step_known
    steps = render_with_context("ARRAY", ["R1", "3"], { display_num: 4 })
    # Group headers ("...set the following values:") are purple Skips with the
    # {{SELECT_VALUES}} shortcut; everything else is a Set or a Del.
    headers, body_steps = steps.partition { |s| s.desc.include?("set the following values:") }
    assert body_steps.all? { |s| %i[set del].include?(s.type) }, "non-header ARRAY substeps are Sets/Dels"
    assert headers.all? { |s| s.type == :skip && s.paste.first == "{{SELECT_VALUES}}" },
           "ARRAY group headers are purple Skips carrying the {{SELECT_VALUES}} shortcut"
    body = body_blob(steps)
    lines = body.lines.map(&:chomp)
    assert_includes lines[0], "1. On ObjectHeap, in the first empty row, set the following values:"
    assert_includes lines[0], "{{SELECT_VALUES}}\t{{NAV_HEAP_NEXT}}"
    assert_includes lines[0], '"ary_" & MAX(CallStack_frame_id) & "_" & 4'
    # length row
    assert_includes body, "1b. In column B (key), type:\tlength"
    assert_includes body, "1c. In column C (value), type:\t3"
    assert_includes body, "1d. In column D (class), type:\tArray"
    # element rows keyed 0,1,2 from R1,R2,R3
    assert_includes body, "2b. In column B (key), type:\t0"
    assert_includes body, "2c. In column C (value), type:\t=Editable_R1"
    assert_includes body, "3c. In column C (value), type:\t=Editable_R2"
    assert_includes body, "4c. In column C (value), type:\t=Editable_R3"
    # elements past the dest are cleared (red Del steps), then the array obj_id
    # lands in R1.
    clears = steps.select { |s| s.desc.start_with?("5. Clear", "6. Clear") }
    assert clears.all? { |s| s.type == :del }, "Clear steps are Dels"
    assert_includes body, "Clear R2."
    assert_includes body, "Clear R3."
    assert_match(/Set R1 to \(the array's obj_id\):\t="ary_" & MAX\(CallStack_frame_id\) & "_" & 4\t\{\{NAV_REG:R1\}\}/, body)
  end

  def test_array_empty_when_step_known
    steps = render_with_context("ARRAY", ["R1", "0"], { display_num: 4 })
    body = body_blob(steps)
    assert_includes body, "1b. In column B (key), type:\tlength"
    assert_includes body, "1c. In column C (value), type:\t0"
    refute_includes body, "Clear R"
    assert_includes body, "Set R1 to (the array's obj_id):"
  end

  def test_hash_falls_back_to_descriptive_when_no_context
    steps = render("HASH", ["R5", "2"])
    assert_equal :set, steps.first.type
    body = body_blob(steps)
    assert_includes body, "2 pair"
    assert_includes body, "R5 through R8"
  end

  def test_hash_packs_pairs_to_object_heap_when_step_known
    steps = render_with_context("HASH", ["R5", "2"], { display_num: 7 })
    # Group headers ("...set the following values:") are purple Skips with the
    # {{SELECT_VALUES}} shortcut; everything else is a Set or a Del.
    headers, body_steps = steps.partition { |s| s.desc.include?("set the following values:") }
    assert body_steps.all? { |s| %i[set del].include?(s.type) }, "non-header HASH substeps are Sets/Dels"
    assert headers.all? { |s| s.type == :skip && s.paste.first == "{{SELECT_VALUES}}" },
           "HASH group headers are purple Skips carrying the {{SELECT_VALUES}} shortcut"
    body = body_blob(steps)
    lines = body.lines.map(&:chomp)
    assert_includes lines[0], "1. On ObjectHeap, in the first empty row, set the following values:"
    assert_includes lines[1], "1a. In column A (obj_id), type:"
    assert_includes lines[1], '"hash_" & MAX(CallStack_frame_id) & "_" & 7'
    assert_includes body, "On ObjectHeap, in the first empty row, set the following values:"
    assert_includes body, "On the next empty row of ObjectHeap, set the following values:"
    assert_includes body, "{{SELECT_VALUES}}\t{{NAV_HEAP_NEXT}}"
    assert_includes body, "a. In column A (obj_id), type:"
    assert_includes body, "b. In column B (key), type:"
    assert_includes body, "c. In column C (value), type:"
    assert_includes body, '"hash_" & MAX(CallStack_frame_id) & "_" & 7'
    assert_includes body, "=Editable_R5"
    assert_includes body, "=Editable_R8"
    assert_includes body, "Clear R6."
    assert_includes body, "Clear R7."
    assert_includes body, "Clear R8."
    assert_includes body, "Set R5 to:"
    refute_includes body, "Clear R5.\t\t{{NAV_REG:R5}}"
    # The register clears are red Del steps.
    assert steps.select { |s| s.desc.include?("Clear R") }.all? { |s| s.type == :del }
  end

  def test_hash_zero_pairs_just_assigns_obj_id
    steps = render_with_context("HASH", ["R5", "0"], { display_num: 3 })
    assert_equal 1, steps.length
    assert_equal :set, steps.first.type
    body = body_blob(steps)
    assert_includes body, "Set R5 to:"
    assert_includes body, '"hash_" & MAX(CallStack_frame_id) & "_" & 3'
    refute_includes body, "On ObjectHeap"
  end

  def test_jmp
    body = render("JMP", ["028"])
    assert_equal 1, body.length
    assert_equal :skip, body.first.type
    assert_includes body.first.desc, "address 028"
  end

  def test_jmp_renders_step_link_when_addr_known
    body = render_with_context("JMP", ["010"], { addr_to_step_num: { 10 => 4 } })
    assert_equal 1, body.length
    s = body.first
    assert_equal :jump, s.type
    assert_includes s.desc, "Skip to step 4"
    assert_equal "{{STEP_LINK:4}}", s.link
    refute_includes s.desc, "address 010"
  end

  def test_jmp_forward_is_single_line
    body = render_with_context("JMP", ["050"],
                               { addr_to_step_num: { 50 => 20 }, display_num: 10 })
    assert_equal 1, body.length
    s = body.first
    assert_equal :jump, s.type
    assert_equal "➜ JUMP", s.col_a
    assert_equal "Skip to step 20.", s.desc
    assert_equal "{{STEP_LINK:20}}", s.link
  end

  def test_jmp_backward_emits_notes_clear_loop_ritual
    # target step (11) < current step (25) => loop back-edge: clear this
    # iteration's Notes before jumping, scoped to steps 11-25.
    body = render_with_context("JMP", ["028"],
                               { addr_to_step_num: { 28 => 11 }, display_num: 25 })
    assert_equal 2, body.length
    # The clear-notes IS the step (header line) — a red delete, no throwaway preamble.
    clear = body[0]
    assert_equal :del, clear.type
    assert_includes clear.desc, "backward jump"
    assert_includes clear.desc, "clear the notes column for this iteration's steps (11–25)"
    assert_equal "{{NOTES_CLEAR:11:25}}", clear.link
    back = body[1]
    assert_equal :jump, back.type
    assert_equal "Jump back to step 11.", back.desc
    assert_equal "{{STEP_LINK:11}}", back.link
  end

  def test_jmpif
    steps = render("JMPIF", ["R5", "035"])
    assert_equal 1, steps.length
    s = steps.first
    # No step mapping in context -> the prose decide/continue branch: a purple
    # skip (no link), exactly as classify_op_fill tinted it.
    assert_equal :skip, s.type
    assert_equal "• SKIP", s.col_a
    assert_equal "", s.link
    assert_includes s.desc, "value in R5 is truthy"
    assert_includes s.desc, "address 035"
  end

  def test_jmpif_renders_conditional_step_link_when_addr_known
    steps = render_with_context("JMPIF", ["R5", "035"], { addr_to_step_num: { 35 => 12 }, display_num: 7 })
    assert_equal 1, steps.length
    s = steps.first
    # Steady state is the single-step "Continue" fall-through: purple :skip.
    # The {{STEP_LINK_IF}} token in the link column is what the generator
    # resolves into the gated link + yellow-on-skip CF (not a hand flip).
    assert_equal :skip, s.type
    assert_equal "• SKIP", s.col_a
    assert_includes s.desc, '"Continue to step 8"'
    assert_includes s.desc, '"Skip to step 12"'
    assert_includes s.desc, "ISBLANK(Editable_R5)"
    assert_equal "{{STEP_LINK_IF:truthy:R5:12:8}}", s.link
  end

  def test_strcat_strips_parens
    steps = render("STRCAT", ["R3", "(R4)"])
    assert_equal 1, steps.length
    s = steps.first
    assert_equal :set, s.type
    assert_equal "Set R3 to:", s.desc
    assert_equal "{{NAV_REG:R3}}", s.link
    body = body_blob(steps)
    assert_includes body, "R3"
    assert_includes body, "R4"
    assert_includes body, "Editable_R3 &"
    assert_includes body, "Editable_R4"
    refute_includes body, "(R4)"
  end

  def test_setmcnst
    steps = render("SETMCNST", ["(R4)::Bar", "R3"])
    assert_equal 1, steps.length
    s = steps.first
    assert_equal :set, s.type
    assert_includes s.desc, "constant Bar"
    assert_includes s.desc, "module/class held in R4"
    assert_includes s.desc, "value in R3"
  end

  def test_return
    steps = render("RETURN", ["R3"])
    body = body_blob(steps)
    assert_includes body, "Set R0 to:"
    assert_includes body, "Editable_R3"
    assert_includes body, "▶"
    # The structural types: blue Set R0, green Returning-column sync,
    # red ▶-delete, red caller-notes clear.
    assert_equal %i[set sync del del], steps.map(&:type)
  end

  def test_return_clear_notes_treats_count_zero_as_no_caller
    # The clear-notes step (the last RETURN step) evaluates AFTER step 3
    # deletes the ▶ row. Post-delete count == 0 means main returned and
    # there's nothing to clear; count >= 1 means a caller is now active and
    # its leftover notes must be cleared.
    body = body_blob(render("RETURN", ["R3"]))
    assert_includes body, "COUNTA(CallStack_irep) = 0"
    refute_includes body, "COUNTA(CallStack_irep) <= 1"
    assert_includes body, "No caller — nothing to clear."
  end

  def test_return_clears_caller_notes_and_has_no_resume_jump_step
    # The shared irep notes can't track several activations. _prep clears
    # them on entry; RETURN must clear them on the way out too, or the
    # resuming caller's back-link reads the just-returned callee's leftover
    # notes instead of its parked position (recursion gets stuck). There is
    # NO explicit "resume → jump to caller" step: the top-of-sheet "back to
    # active frame" link (which the auto-executor uses too) routes there
    # once the ▶ row is deleted, so clear-notes is the final RETURN step.
    body = body_blob(render("RETURN", ["R3"]))
    lines = body.lines.map(&:rstrip)
    clear_idx = lines.index { |l| l.include?("Clear the notes column of the sheet you're returning to") }
    refute_nil clear_idx, "RETURN must have a notes-clear step"
    assert_includes body, 'HYPERLINK("#Nav_prep_notes", "→ select Notes to delete")'
    refute_includes body, "Resume on step",
      "RETURN must not emit an explicit resume-jump step"
    refute_includes body, "Resume at frame entry",
      "RETURN must not emit an explicit resume-jump step"
    refute_includes body, "Click here to jump",
      "RETURN must not emit an explicit resume-jump link"
    # clear-notes is the last non-blank step.
    assert_equal clear_idx, lines.rindex { |l| !l.strip.empty? },
      "clear-notes must be the final RETURN step"
  end

  def test_retnil
    body = body_blob(render("RETNIL", []))
    assert_includes body, "Set R0 to:"
    assert_includes body, "nil"
  end

  def test_send_puts_one_arg
    body = body_blob(render("SSEND", ["R3", ":puts", "n=1"]))
    assert_includes body, "stdout"
    assert_includes body, "Editable_R4"
    assert_includes body, "Clear R3"
  end

  def test_send_puts_zero_args
    body = body_blob(render("SSEND0", ["R3", ":puts"]))
    assert_includes body, "blank row to the `stdout` sheet"
    assert_includes body, "Clear R3"
  end

  def test_send_puts_multi_args
    body = body_blob(render("SSEND", ["R3", ":puts", "n=3"]))
    assert_includes body, "stdout"
    assert_includes body, "TEXTJOIN"
    assert_includes body, "Editable_R4"
    assert_includes body, "Editable_R6"
  end

  def test_send_print
    body = body_blob(render("SSEND", ["R3", ":print", "n=1"]))
    assert_includes body, "stdout"
    assert_includes body, "no new row"
    assert_includes body, "Editable_R4"
  end

  def test_send_p_one_arg
    body = body_blob(render("SSEND", ["R3", ":p", "n=1"]))
    assert_includes body, "inspect-form"
    assert_includes body, "Editable_R4"
  end

  def test_send_p_zero_args
    body = body_blob(render("SSEND0", ["R3", ":p"]))
    assert_includes body, "Do nothing"
    assert_includes body, "Clear R3"
    refute_includes body, "blank line"
  end

  def test_send_rand_no_arg_emits_volatile_rand_formula
    assert_set render("SEND0", ["R5", ":rand"]), dest: "R5", value: "=RAND()"
  end

  def test_send_rand_on_self_uses_volatile_rand_formula
    assert_set render("SSEND0", ["R3", ":rand"]), dest: "R3", value: "=RAND()"
  end

  # The bound is coerced with IFERROR(VALUE(x), x) before every use: integer
  # literals paste as TEXT, and the raw `n = INT(n)` integer-check compares
  # text "10" against the number 10 (FALSE), which wrongly routes to the
  # RAND()*n FLOAT branch — `rand(10)` then returns a non-integer.
  def test_send_rand_with_arg_branches_int_vs_float
    n = "IFERROR(VALUE(Editable_R6), Editable_R6)"
    assert_set render("SEND", ["R5", ":rand", "n=1"]), dest: "R5",
      value: "=IFERROR(IF(#{n}<=0, RAND(), IF(#{n}=INT(#{n}), RANDBETWEEN(0, #{n}-1), RAND()*#{n})), RAND())"
  end

  def test_send_rand_with_two_args_falls_through_to_ritual
    body = body_blob(render("SEND", ["R5", ":rand", "n=2"]))
    refute_includes body, "=RAND()"
    refute_includes body, "RANDBETWEEN"
    assert_includes body, ":rand"
  end

  def test_send_to_s_emits_string_coercion_formula
    body = body_blob(render("SEND0", ["R5", ":to_s"]))
    assert_includes body, "Set R5 to:",
      "to_s must render as a Set-formula step, not prose " \
      "(prose leaves the value cell empty → renderer pastes an 'x' placeholder)"
    # Symbols round-trip as `:foo`; to_s drops the leading colon. The
    # final `&""` coerces numbers to text so the cell displays as a string.
    assert_includes body,
      %{=IF(LEFT(Editable_R5, 1)=":", MID(Editable_R5, 2, 1000), Editable_R5&"")}
    assert_includes body, "{{NAV_REG:R5}}"
  end

  def test_send_to_i_emits_truncating_formula
    body = body_blob(render("SEND0", ["R5", ":to_i"]))
    assert_includes body, "Set R5 to:",
      "to_i must render as a Set-formula step, not prose"
    # TRUNC matches Ruby's truncate-toward-zero (not Excel's INT which floors).
    # IFERROR + 0 fallback matches `"abc".to_i == 0`.
    assert_includes body, "=IFERROR(TRUNC(VALUE(Editable_R5)), 0)"
    assert_includes body, "{{NAV_REG:R5}}"
  end

  def test_send_to_f_emits_value_coercion_formula
    body = body_blob(render("SEND0", ["R5", ":to_f"]))
    assert_includes body, "Set R5 to:",
      "to_f must render as a Set-formula step, not prose"
    assert_includes body, "=IFERROR(VALUE(Editable_R5), 0)"
    assert_includes body, "{{NAV_REG:R5}}"
  end

  def test_send_to_i_on_self_uses_r0
    # SSEND0 R3 :to_i means `self.to_i`; receiver_reg is R0 (self),
    # destination is R3.
    body = body_blob(render("SSEND0", ["R3", ":to_i"]))
    assert_includes body, "Set R3 to:"
    assert_includes body, "=IFERROR(TRUNC(VALUE(Editable_R0)), 0)"
    assert_includes body, "{{NAV_REG:R3}}"
  end

  def test_send_new_with_args
    body = body_blob(render("SEND", ["R5", ":new", "n=2"]))
    assert_includes body, "On the next empty row of ObjectHeap"
    assert_includes body, ":initialize"
    assert_includes body, "Set R5 to"
    # SEND ritual is now inlined after the allocation steps
    assert_includes body, "Switch to CallStack"
    assert_includes body, "parked_at_step"
  end

  def test_send_new_no_args
    body = body_blob(render("SEND0", ["R5", ":new"]))
    assert_includes body, "On the next empty row of ObjectHeap"
    assert_includes body, ":initialize"
    refute_includes body, "Pass the value"
  end

  def test_send_length
    assert_set render("SEND0", ["R5", ":length"]), dest: "R5",
      value: "=IFERROR(INDEX(ObjectHeap_value, MATCH(Editable_R5 & \"|length\", ObjectHeap_lookup_key, 0)), LEN(Editable_R5))"
  end

  def test_send_size_aliases_length
    body = body_blob(render("SEND0", ["R5", ":size"]))
    assert_includes body, %{MATCH(Editable_R5 & "|length", ObjectHeap_lookup_key, 0)}
  end

  def test_ssend0_length_uses_self_receiver
    body = body_blob(render("SSEND0", ["R5", ":length"]))
    assert_includes body, %{MATCH(Editable_R0 & "|length", ObjectHeap_lookup_key, 0)}
  end

  def test_send_aref
    assert_set render("SEND", ["R5", ":[]", "n=1"]), dest: "R5",
      value: "=IFERROR(INDEX(ObjectHeap_value, MATCH(Editable_R5 & \"|\" & Editable_R6, ObjectHeap_lookup_key, 0)), MID(Editable_R5, Editable_R6 + 1, 1))"
  end

  def test_ssend_aref_uses_self_receiver
    body = body_blob(render("SSEND", ["R5", ":[]", "n=1"]))
    assert_includes body, %{MATCH(Editable_R0 & "|" & Editable_R6, ObjectHeap_lookup_key, 0)}
  end

  def test_send_aset
    body = body_blob(render("SEND", ["R5", ":[]=", "n=2"]))
    assert_includes body, "set index/key R6 to the value in R7"
    assert_includes body, "put R7 in R5"
  end

  def test_send_push
    body = body_blob(render("SEND", ["R5", ":<<", "n=1"]))
    assert_includes body, "(new element)"
    assert_includes body, "=Editable_R6"
    assert_includes body, "Set the length cell on ObjectHeap to:",
      "the bump step must use the standard Set-step shape so the framework idem-skip downgrade fires"
    assert_includes body, "{{NAV_HEAP_LENGTH:Editable_R5}}",
      "the bump step's link must use the parameterized NAV_HEAP_LENGTH token so idem-skip can recognize the destination"
    assert_includes body, "COUNTIF(ObjectHeap_obj_id, Editable_R5)",
      "the bump value cell must be the stable target length (element count) so dest==value idem-skip works"
  end

  def test_sendb_each_is_a_real_send_ritual
    # `each` is no longer short-circuited: it dispatches through the
    # normal SEND ritual, resolving Array#each's irep via the heap
    # class-chain lookup.
    body = body_blob(render("SENDB", ["R5", ":each", "n=0"]))
    refute_includes body, "For each item"
    assert_includes body, "Switch to CallStack and set these on the row marked ▶:"
    assert_includes body, %{MATCH(Editable_R5 & "|:each", ObjectHeap_lookup_key, 0)}
    assert_includes body, %{MATCH("Class|name|" & INDEX(ObjectHeap_class, MATCH(Editable_R5, ObjectHeap_obj_id, 0))}
  end

  def test_block_allocates_proc_on_heap
    steps = render_with_context("BLOCK", ["R2", "I[0]"],
                                { display_num: 5,
                                  children: [{ idx: 0, label: "block_0" }] })
    # Group-header rows ("...set the following values:") are purple skips that
    # carry the {{SELECT_VALUES}} bulk shortcut in helpers; the per-column
    # writes beneath them are blue Sets.
    headers, writes = steps.partition { |s| s.desc.include?("set the following values:") }
    assert writes.all? { |s| s.type == :set }, "every non-header BLOCK substep is a Set"
    assert headers.all? { |s| s.type == :skip }, "BLOCK group headers are purple Skips"
    assert headers.all? { |s| s.paste.first == "{{SELECT_VALUES}}" },
           "BLOCK skip headers carry the {{SELECT_VALUES}} shortcut as a helper"
    body = body_blob(steps)
    assert_includes body, '"proc_" & MAX(CallStack_frame_id) & "_" & 5'
    assert_includes body, "1c. In column C (value), type:\tproc"
    assert_includes body, "2b. In column B (key), type:\tirep"
    assert_includes body, "2c. In column C (value), type:\tblock_0"
    assert_includes body, "3b. In column B (key), type:\tself"
    assert_includes body, "3c. In column C (value), type:\t=Editable_R0"
    assert_includes body, "In column B (key), type:\tupper"
    assert_includes body, "In column B (key), type:\tclosure_frame_id"
    assert_includes body, "Set R2 to (the Proc's obj_id):"
  end

  def test_send_ritual_helper_formulas_use_sheet_qualified_editable_refs
    # The "Append a new row" line (sub-step 3) and the individual irep /
    # proc_id sub-steps reference Editable_R<a>. Editable_R<n> is
    # sheet-scoped to the irep sheet; if pasted to CallStack (which is
    # the destination) the reference doesn't resolve and the cell falls
    # through to #NAME?. Qualify with the irep sheet name so paste-as-
    # formula works.
    body = body_blob(render_with_context("SEND0", ["R3", ":call"], { irep_name: "main" }))
    refute_match(/MATCH\(Editable_R3 &/, body,
      "irep lookup must qualify Editable_R3 with the irep sheet name to be paste-safe")
    assert_match(%r{MATCH\('irep_main'!Editable_R3 &}, body,
      "irep lookup should use 'irep_<name>'!Editable_R3 (paste-safe)")
  end

  def test_send_ritual_active_row_bulk_paste_leaves_proc_id_blank
    # The "Switch to CallStack and set these on the row marked ▶" line
    # has a SELECT_VALUES bulk paste covering the parked_at_step +
    # return_into_reg pair on the caller's active row. After the column
    # reorder these are at E and G (not adjacent — F is proc_id). The
    # helpers must include a blank between them so a paste covers E:G
    # without overwriting F (proc_id) with return_into.
    body = body_blob(render("SEND", ["R5", ":foo", "n=0"]))
    active_row_line = body.lines.find { |l| l.include?("Switch to CallStack and set these on the row marked ▶") }
    refute_nil active_row_line
    parts = active_row_line.chomp.split("\t")
    # desc, value(empty), SELECT_VALUES, NAV_CS_PARKED, parked_value, blank(F=proc_id), return_into_value
    assert_equal 7, parts.length,
      "active-row helper should have 7 parts (incl blank F so E:G paste skips proc_id), got: #{parts.inspect}"
    assert_equal "{{SELECT_VALUES}}", parts[2]
    assert_equal "{{NAV_CS_PARKED}}", parts[3]
    assert_equal "", parts[5], "helper at F (proc_id) must be blank so paste doesn't overwrite it"
    assert_equal "R5", parts[6], "return_into helper must be at position 6 (column G)"
  end

  def test_send_ritual_labels_match_current_column_layout
    # After the column reorder, return_into_reg moved from column F to G.
    # The user-facing labels in sub-step 1b must match the actual column
    # the NAV link targets, or the user reads "(column F)" and types into
    # the proc_id cell instead of the return_into cell.
    %w[SEND EXEC].each do |op|
      args = op == "SEND" ? ["R5", ":foo", "n=0"] : ["R2", "Foo"]
      body = body_blob(render(op, args))
      refute_match(/return_into_reg \(column F\)/, body,
        "#{op}: return_into_reg label should not say column F (it's column G now)")
      assert_match(/return_into_reg \(column G\)/, body,
        "#{op}: return_into_reg label should say column G")
    end
  end

  def test_send_ritual_writes_callstack_fields_in_column_order
    # The SEND ritual's new-frame sub-steps must hit CallStack columns in
    # left-to-right order, so the human types straight across the row
    # without skipping back over a column. The expected sequence is:
    #   B frame_id -> C irep -> D base_offset -> E parked_at_step
    #   -> F proc_id -> G return_into_reg
    body = body_blob(render("SEND", ["R5", ":foo", "n=0"]))
    cs_field_re = /\{\{NAV_CS_NEXT_([A-Z])\}\}/
    cols = body.lines.flat_map { |l| l.scan(cs_field_re).map(&:first) }
    expected = %w[B C D E F G]
    assert_equal expected, cols,
      "SEND ritual should write columns in left-to-right order #{expected.inspect}, got #{cols.inspect}"
  end

  def test_send_call_dispatches_to_proc_irep
    # `f.call` (where f is a Proc) compiles to SEND0 / SEND :call — a
    # standard SEND, NOT BLKCALL. The SEND ritual must recognize `:call`
    # as a Proc dispatch and look the irep up on the receiver's `|irep`
    # row, not via the class chain (Procs have no `:call` method row on
    # heap). It must also set the new frame's proc_id to the receiver
    # so GETUPVAR inside the proc can find which Proc is running.
    body = body_blob(render("SEND0", ["R3", ":call"]))
    # The irep lookup should consult the receiver's |irep row.
    assert_match(/Editable_R3 & "\|irep"/, body,
      "SEND :call should look up irep on the receiver's heap row (Proc dispatch)")
    # The proc_id sub-step should set proc_id to the receiver, not leave it blank.
    proc_id_lines = body.lines.grep(/proc_id/)
    refute_empty proc_id_lines, "expected a proc_id sub-step in SEND :call output"
    assert(proc_id_lines.any? { |l| l.include?("=Editable_R3") },
      "SEND :call's proc_id should be the receiver Editable_R3, got: #{proc_id_lines.join}")
  end

  def test_blkpush_reads_frame_block_arg
    steps = render("BLKPUSH", ["R4", "0:0:0:0"])
    assert_equal 1, steps.length
    s = steps.first
    assert_equal :set, s.type
    assert_equal "✎ SET", s.col_a
    assert_equal "Set R4 to (this frame's block argument, R1):", s.desc
    assert_equal "=Editable_R1", s.value
    assert_equal "{{NAV_REG:R4}}", s.link
  end

  def test_blkcall_pushes_proc_irep_frame
    body = body_blob(render_with_context("BLKCALL", ["R4", "1"], { display_num: 19 }))
    assert_includes body, "Switch to CallStack and set these on the row marked ▶:"
    assert_includes body, %{=IFERROR(INDEX(ObjectHeap_value, MATCH(Editable_R4 & "|irep", ObjectHeap_lookup_key, 0))}
    assert_includes body, "base_offset (last ready frame's base + 4*8"
  end

  def test_sendb_map
    body = body_blob(render("SENDB", ["R5", ":map", "n=0"]))
    assert_includes body, "Collect every block result into a new array"
  end

  def test_sendb_collect_aliases_map
    body = body_blob(render("SENDB", ["R5", ":collect", "n=0"]))
    assert_includes body, "Collect every block result into a new array"
  end

  def test_sendb_select
    body = body_blob(render("SENDB", ["R5", ":select", "n=0"]))
    assert_includes body, "Keep only the items where the block result is truthy"
  end

  def test_sendb_reject
    body = body_blob(render("SENDB", ["R5", ":reject", "n=0"]))
    assert_includes body, "Drop the items where the block result is truthy"
  end

  def test_sendb_times_dispatches_through_send_ritual
    body = body_blob(render("SENDB", ["R5", ":times", "n=0"]))
    refute_includes body, "from `0` up to (but not including)"
    assert_includes body, "Switch to CallStack"
    assert_includes body, "|:times"
  end

  def test_send_ritual_includes_primitive_class_fallback
    body = body_blob(render("SENDB", ["R5", ":times", "n=0"]))
    assert_includes body, "Class|name|"
    assert_includes body, "\"Integer\""
  end

  def test_sendb_find
    body = body_blob(render("SENDB", ["R5", ":find", "n=0"]))
    assert_includes body, "Stop at the first item whose block result is truthy"
  end

  def test_send_generic_fallback_for_unknown_method
    body = body_blob(render("SEND", ["R5", ":bar", "n=1"]))
    assert_includes body, ":bar"
    assert_includes body, "Editable_R5"
    assert_includes body, "return_into_reg:"
    assert_includes body, "R5"
    assert_includes body, "parked_at_step (column E):"
  end

  def test_sendb_generic_fallback_for_unknown_method
    body = body_blob(render("SENDB", ["R5", ":bar", "n=0"]))
    assert_includes body, ":bar"
    assert_includes body, "Editable_R5"
    assert_includes body, "parked_at_step (column E):"
  end

  def test_send_iteration_method_without_block_falls_through_generic
    body = body_blob(render("SEND", ["R5", ":each", "n=0"]))
    assert_includes body, ":each"
    assert_includes body, "Editable_R5"
    assert_includes body, "parked_at_step (column E):"
  end

  def test_enter_argc_check_excludes_optional_and_keyword_params
    # def bob(x, y = 1, lol: 123) compiles to ENTER 1:1:0:0:1:0:0:0
    body = body_blob(render("ENTER", ["1:1:0:0:1:0:0:0"]))
    assert_includes body, "Argument check ok!"
    assert_includes body, "expected 1)"
    refute_includes body, "expected 3)"
    refute_includes body, "expected 2)"
  end

  def test_enter_strict_when_no_opt_no_rest
    body = body_blob(render("ENTER", ["2:0:0:0:0:0:0:0"]))
    assert_includes body, "expected 2)"
    assert_includes body, "= 2"
    refute_includes body, ">= 2"
  end

  def test_enter_lenient_when_opt_present
    body = body_blob(render("ENTER", ["1:2:0:0:0:0:0:0"]))
    assert_includes body, ">= 1"
  end

  def test_enter_post_rest_required_counts_toward_required
    body = body_blob(render("ENTER", ["1:0:1:1:0:0:0:0"]))
    assert_includes body, "expected 2)"
    assert_includes body, "Argument check ok!"
  end

  def test_enter_no_params_passes
    body = body_blob(render("ENTER", ["0:0:0:0:0:0:0:0"]))
    assert_includes body, "Argument check ok!"
    assert_includes body, "expected 0)"
  end

  # Comprehensive aspec coverage: every combination of mandatory/optional
  # positionals, *rest, post-rest mandatories, mandatory + optional kwargs,
  # **kwrest, and &block. Each row is { aspec: "req:opt:rest:post:key:kdict:block:noblock",
  # ruby: "Ruby signature this aspec corresponds to",
  # expected: <number ENTER expects>, strict: <true means '=' comparator, false '>=' >.
  ENTER_CASES = [
    # No params
    { aspec: "0:0:0:0:0:0:0:0", ruby: "()",                            expected: 0, strict: true  },
    # Mandatory positionals only
    { aspec: "1:0:0:0:0:0:0:0", ruby: "(a)",                           expected: 1, strict: true  },
    { aspec: "2:0:0:0:0:0:0:0", ruby: "(a, b)",                        expected: 2, strict: true  },
    { aspec: "3:0:0:0:0:0:0:0", ruby: "(a, b, c)",                     expected: 3, strict: true  },
    # Optional positionals only
    { aspec: "0:1:0:0:0:0:0:0", ruby: "(a=1)",                         expected: 0, strict: false },
    { aspec: "0:2:0:0:0:0:0:0", ruby: "(a=1, b=2)",                    expected: 0, strict: false },
    # Mandatory + optional positionals
    { aspec: "1:1:0:0:0:0:0:0", ruby: "(a, b=1)",                      expected: 1, strict: false },
    { aspec: "2:1:0:0:0:0:0:0", ruby: "(a, b, c=1)",                   expected: 2, strict: false },
    { aspec: "1:2:0:0:0:0:0:0", ruby: "(a, b=1, c=2)",                 expected: 1, strict: false },
    # *rest only
    { aspec: "0:0:1:0:0:0:0:0", ruby: "(*rest)",                       expected: 0, strict: false },
    { aspec: "1:0:1:0:0:0:0:0", ruby: "(a, *rest)",                    expected: 1, strict: false },
    { aspec: "1:1:1:0:0:0:0:0", ruby: "(a, b=1, *rest)",               expected: 1, strict: false },
    # post-rest required (post)
    { aspec: "0:0:1:1:0:0:0:0", ruby: "(*rest, z)",                    expected: 1, strict: false },
    { aspec: "1:0:1:1:0:0:0:0", ruby: "(a, *rest, z)",                 expected: 2, strict: false },
    { aspec: "1:1:1:1:0:0:0:0", ruby: "(a, b=1, *rest, z)",            expected: 2, strict: false },
    { aspec: "1:0:1:2:0:0:0:0", ruby: "(a, *rest, y, z)",              expected: 3, strict: false },
    # Mandatory kwargs (mruby aspec sees `a:` and `a: 1` the same way: key counts both)
    { aspec: "0:0:0:0:1:0:0:0", ruby: "(a:)",                          expected: 0, strict: true  },
    { aspec: "0:0:0:0:2:0:0:0", ruby: "(a:, b:)",                      expected: 0, strict: true  },
    # Optional kwargs
    { aspec: "0:0:0:0:1:0:0:0", ruby: "(a: 1)",                        expected: 0, strict: true  },
    { aspec: "0:0:0:0:2:0:0:0", ruby: "(a: 1, b: 2)",                  expected: 0, strict: true  },
    # Mandatory positional + kwargs
    { aspec: "1:0:0:0:1:0:0:0", ruby: "(a, b:)",                       expected: 1, strict: true  },
    { aspec: "1:1:0:0:1:0:0:0", ruby: "(a, b=1, lol: 123)",            expected: 1, strict: false },
    { aspec: "1:1:0:0:2:0:0:0", ruby: "(a, b=1, lol: 123, qwe: 345)",  expected: 1, strict: false },
    # **kwrest
    { aspec: "0:0:0:0:0:1:0:0", ruby: "(**rest)",                      expected: 0, strict: true  },
    { aspec: "1:0:0:0:0:1:0:0", ruby: "(a, **rest)",                   expected: 1, strict: true  },
    { aspec: "1:0:0:0:1:1:0:0", ruby: "(a, b:, **rest)",               expected: 1, strict: true  },
    # &block
    { aspec: "0:0:0:0:0:0:1:0", ruby: "(&blk)",                        expected: 0, strict: true  },
    { aspec: "1:0:0:0:0:0:1:0", ruby: "(a, &blk)",                     expected: 1, strict: true  },
    # Everything-and-the-kitchen-sink combos
    { aspec: "1:1:1:1:1:1:1:0", ruby: "(a, b=1, *r, c, d:, **kw, &blk)", expected: 2, strict: false },
    { aspec: "2:1:1:0:2:1:1:0", ruby: "(a, b, c=1, *r, x:, y:, **kw, &blk)", expected: 2, strict: false }
  ].freeze

  ENTER_CASES.each_with_index do |c, i|
    define_method("test_enter_aspec_#{i}_#{c[:aspec].gsub(":", "_")}") do
      body = body_blob(render("ENTER", [c[:aspec]]))
      assert_includes body, "expected #{c[:expected]})",
        "[#{c[:ruby]}] aspec=#{c[:aspec]} should yield expected=#{c[:expected]}"
      cmp = c[:strict] ? "= " : ">= "
      assert_includes body, "#{cmp}#{c[:expected]}",
        "[#{c[:ruby]}] aspec=#{c[:aspec]} should use #{c[:strict] ? 'strict (=)' : 'lenient (>=)'} comparator"
      assert_includes body, "Argument check ok!",
        "[#{c[:ruby]}] aspec=#{c[:aspec]} should still emit the OK branch text"
    end
  end

  def test_enter_argc_column_uses_placeholder_resolved_at_write_time
    # The ENTER argc lookup must point at the {{ARGC_COL}} placeholder rather
    # than a hardcoded column letter — the Python side substitutes the actual
    # column once it knows where the hidden argc cell landed (it shifts when
    # we add/remove visible columns like Notes).
    body = body_blob(render("ENTER", ["1:0:0:0:0:0:0:0"]))
    assert_includes body, "{{ARGC_COL}}",
      "ENTER's argc lookup formula must use the {{ARGC_COL}} placeholder"
    refute_match(/'!F"/, body,
      "ENTER must not hardcode column F — it shifts when columns are added")
  end

  def test_enter_initializes_kwargs_register_when_keys_present
    # def bob(x, y = 1, lol: 123) — req=1, opt=1, key=1 → kw_reg = req+opt+rest+post+1 = 3
    steps = render("ENTER", ["1:1:0:0:1:0:0:0"])
    body = body_blob(steps)
    assert_includes body, "Set R3 to:"
    assert_includes body, '="kwargs_" & MAX(CallStack_frame_id)'
    # Structural types: purple arg-check skip, then the blue kwargs-register set.
    assert_equal %i[skip set], steps.map(&:type)
  end

  def test_enter_no_kwargs_init_when_no_keys
    body = body_blob(render("ENTER", ["2:0:0:0:0:0:0:0"]))
    refute_includes body, "kwargs_"
  end

  def test_key_p_uses_object_heap_lookup_when_kw_register_known
    body = render_with_context("KEY_P", ["R5", ":lol"], { local_vars: { 3 => "**" } })
    assert_equal 1, body.length
    s = body.first
    assert_equal :set, s.type
    assert_equal "Set R5 to:", s.desc
    assert_includes s.value, "ISNUMBER(MATCH(Editable_R3"
    assert_includes s.value, ":lol"
    assert_includes s.value, "ObjectHeap_lookup_key"
    assert_equal "{{NAV_REG:R5}}", s.link
  end

  def test_karg_emits_lookup_and_delete_steps
    body = render_with_context("KARG", ["R5", ":lol"], { local_vars: { 3 => "**" } })
    assert_equal 2, body.length
    lookup = body[0]
    assert_equal :set, lookup.type
    assert_includes lookup.value, "INDEX(ObjectHeap_value, MATCH(Editable_R3"
    delete = body[1]
    assert_equal :del, delete.type
    assert_includes delete.desc, "Clear cells A, B, C of row "
    assert_includes delete.desc, "ROW(INDEX(ObjectHeap_lookup_key"
    assert_includes delete.link, 'HYPERLINK("#ObjectHeap!A"'
    assert_includes delete.link, ' & ":C" & '
  end

  def test_keyend_uses_countif_against_object_heap
    body = render_with_context("KEYEND", [], { local_vars: { 3 => "**" } })
    assert_equal 1, body.length
    s = body.first
    assert_equal :skip, s.type
    assert_includes s.desc, "COUNTIF(ObjectHeap_obj_id, Editable_R3)"
    assert_includes s.desc, "ArgumentError"
  end

  def test_kwargs_opcodes_fall_back_when_no_kwargs_register
    refute_includes render("KEY_P", ["R5", ":lol"]).map(&:value).join, "ObjectHeap_lookup_key"
    refute_includes render("KARG", ["R5", ":lol"]).map(&:value).join, "INDEX(ObjectHeap_value"
    refute_includes render("KEYEND", []).map(&:desc).join, "COUNTIF"
  end

  def test_tdef_final_step_sets_register_to_method_sym_when_in_frame
    steps = render_with_context("TDEF", ["R1", ":greet", "I[0]"], { frame_nregs: 2 })
    # The "find the first empty row / Paste the 3 cells" group header is a purple
    # Skip carrying the {{SELECT_VALUES}} shortcut; the rest are Sets.
    headers, writes = steps.partition { |s| s.desc.include?("Paste the 3 cells") }
    assert writes.all? { |s| s.type == :set }, "every non-header TDEF substep is a Set"
    assert headers.all? { |s| s.type == :skip && s.paste.first == "{{SELECT_VALUES}}" },
           "TDEF group header is a purple Skip carrying the {{SELECT_VALUES}} shortcut"
    last = steps.last
    assert_equal "5. Set R1 to:", last.desc
    assert_equal ":greet", last.value
    assert_equal "{{NAV_REG:R1}}", last.link
    body = body_blob(steps)
    refute_includes body, "Editable_R1"
    refute_includes body, "Switch back to this sheet"
  end

  def test_tdef_omits_final_step_when_dest_register_is_outside_frame
    steps = render_with_context("TDEF", ["R1", ":greet", "I[0]"], { frame_nregs: 1 })
    refute steps.any? { |s| s.desc.include?("Set R1 to:") }
  end

  def test_tdef_paste_step_carries_obj_id_key_value
    steps = render("TDEF", ["R1", ":greet", "I[0]"])
    paste_step = steps.find { |s| s.desc.include?("Paste the 3 cells") }
    refute_nil paste_step
    # Group header: a purple Skip with NO primary link; the {{SELECT_VALUES}}
    # bulk shortcut leads its helper cells, followed by the column tokens.
    assert_equal :skip, paste_step.type
    assert_equal "1. Switch to ObjectHeap and find the first empty row. Paste the 3 cells from this row (right of the notes column) into columns A:C.", paste_step.desc
    assert_equal "", paste_step.value
    assert_equal "", paste_step.link
    assert_equal ["{{SELECT_VALUES}}", "{{NAV_HEAP_NEXT}}", "=Editable_R0", ":greet", "I[0]"], paste_step.paste
  end

  # --- col-A color lock: navigation / decision / no-op rows are purple Skips --
  # These rows summarize the indented sub-steps or are pure read-and-decide
  # no-ops. The pre-migration baseline painted them purple (OP_NAV_FILL) via
  # classify_op_fill. Declaring any of them a blue Set (or red Del) is the exact
  # regression the structural migration must not reintroduce. Lock col A here so
  # it can never pass green again.

  def test_class_group_headers_and_decision_are_purple_skips
    steps = render("CLASS", ["R1", ":Foo"])
    # Step 1 writes the obj_id into the destination register → blue Set.
    assert_equal :set, steps.first.type
    assert_equal "✎ SET", steps.first.col_a
    # The "already on ObjectHeap as … / continue ↓" decision row is a no-op for
    # the worker — purple Skip, no link, no value.
    decision = steps.find { |s| s.desc.include?("is already on ObjectHeap as") }
    refute_nil decision
    assert_equal :skip, decision.type
    assert_equal "• SKIP", decision.col_a
    assert_equal "", decision.link
    assert_equal "", decision.value
    # Both "On the next empty row of ObjectHeap, set the following values:" rows
    # are group headers: purple Skips with an EMPTY link column and the
    # {{SELECT_VALUES}} bulk shortcut living in the helper cells.
    headers = steps.select { |s| s.desc.include?("set the following values:") }
    assert_equal 2, headers.length
    headers.each do |h|
      assert_equal :skip, h.type
      assert_equal "• SKIP", h.col_a
      assert_equal "", h.link, "a group-header Skip has no primary link"
      assert_equal "{{SELECT_VALUES}}", h.paste.first
    end
    # The per-column writes (3a–4d) stay blue Sets.
    writes = steps.reject { |s| s.type == :skip }
    assert writes.all? { |s| s.type == :set && s.col_a == "✎ SET" },
           "CLASS per-column writes are blue Sets"
  end

  def test_matcherr_is_a_purple_skip
    # MATCHERR is a genuine no-op decision ("raise NoMatchingPatternError /
    # otherwise do nothing"). The baseline regex left it grey (neutral); the
    # taxonomy correctly classes it as a purple Skip. This is one of the two
    # documented, intentional grey→purple changes — assert the Skip so the row
    # can't silently drift back to a Set/Del or lose its glyph.
    steps = render("MATCHERR", ["R9"])
    assert_equal 1, steps.length
    s = steps.first
    assert_equal :skip, s.type
    assert_equal "• SKIP", s.col_a
    assert_equal "", s.link
    assert_equal "", s.value
    assert_includes s.desc, "raise NoMatchingPatternError"
  end

  def test_raiseif_is_a_purple_skip
    # RAISEIF re-raises a pending exception or does nothing — a no-op decision
    # row. Baseline painted it purple (its "raise it" desc matched the NAV
    # regex); the taxonomy keeps it a purple Skip. Lock it.
    steps = render("RAISEIF", ["R3"])
    assert_equal 1, steps.length
    s = steps.first
    assert_equal :skip, s.type
    assert_equal "• SKIP", s.col_a
    assert_equal "", s.link
    assert_equal "", s.value
    assert_includes s.desc, "raise it"
  end

  def test_keyend_unknown_keyword_check_is_a_purple_skip
    # KEYEND's "raise ArgumentError on leftover keyword / otherwise do nothing"
    # check is a no-op decision row — purple Skip in the baseline, and it must
    # stay one. (No kwargs register in this context → the descriptive branch.)
    steps = render("KEYEND", [])
    assert_equal 1, steps.length
    s = steps.first
    assert_equal :skip, s.type
    assert_equal "• SKIP", s.col_a
    assert_equal "", s.link
    assert_includes s.desc, "raise ArgumentError"
  end

  def test_def_locate_rows_are_sets
    # DEF's "Read R[a]'s value / Read the method-Proc marker / Type the symbol"
    # locate rows are blue Sets (the worker reads or writes a register). Only the
    # "find the first empty row … Paste the 3 cells" group header collapses to a
    # purple Skip (via the automatic idempotent-heap downgrade) when already
    # filled. Lock the locate rows as Sets so they don't drift to Skip.
    steps = render("DEF", ["R1", ":bark", "(R2)"])
    locate = steps.reject { |s| s.desc.include?("find the first empty row") }
    assert locate.all? { |s| s.type == :set && s.col_a == "✎ SET" },
           "DEF locate rows are blue Sets"
    header = steps.find { |s| s.desc.include?("find the first empty row") }
    refute_nil header
    assert_equal "{{SELECT_VALUES}}", header.paste.first
  end
end

