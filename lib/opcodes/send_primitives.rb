require_relative "arith_ops"
require_relative "range_slice"
require_relative "../human_ruby/extensions"

module Opcodes
  module SendPrimitives
    include ArithOps
    include RangeSlice

    PRIMITIVES = {
      "puts" => :render_puts,
      "print" => :render_print,
      "p" => :render_p,
      "gets" => :render_gets,
      "chomp" => :render_chomp,
      "exit" => :render_exit,
      "rand" => :render_rand,
      "to_s" => :render_to_s,
      "to_i" => :render_to_i,
      "to_f" => :render_to_f,
      "new" => :render_new,
      "length" => :render_length,
      "size" => :render_length,
      "[]" => :render_aref,
      "[]=" => :render_aset,
      "<<" => :render_push,
      "+" => :render_add,
      "-" => :render_sub,
      "*" => :render_mul,
      "/" => :render_div,
      "%" => :render_mod,
      "==" => :render_eq,
      "!=" => :render_neq,
      "<" => :render_lt,
      "<=" => :render_le,
      ">" => :render_gt,
      ">=" => :render_ge
    }.freeze

    # NOTE: `each` and `times` are deliberately NOT short-circuited.
    # Array#each and Integer#times are real Ruby (mruby/mrblib/*.rb) —
    # they're stitched in as real ireps and dispatched through the normal
    # SEND ritual + BLKCALL, so the human steps the genuine `while`/`yield`
    # loop. The others stay primitives until they get the same treatment.
    ITERATION_PRIMITIVES = {
      "map" => :render_map,
      "collect" => :render_map,
      "select" => :render_select,
      "filter" => :render_select,
      "reject" => :render_reject,
      "find" => :render_find,
      "detect" => :render_find
    }.freeze

    def primitive_phrase(sym, dest:, receiver_phrase:, arity:, receiver_reg: nil, receiver_class: nil, with_block: false)
      key = sym.to_s.sub(/^:/, "")
      if !with_block && receiver_class
        entry = HumanRuby::Extensions.lookup(
          receiver_class: receiver_class,
          method: key.to_sym,
          arity: arity[0]
        )
        return render_extension(entry, dest: dest) if entry
      end
      table = with_block ? ITERATION_PRIMITIVES : PRIMITIVES
      name = table[key]
      return nil unless name
      __send__(name, dest: dest, receiver_phrase: receiver_phrase, arity: arity, receiver_reg: receiver_reg)
    end

    # Receiver-class lookbehind for extension dispatch. Returns the class
    # name (e.g. "File") when the most recent writer to `reg` was a
    # GETCONST/GETMCNST loading a constant; nil otherwise. Used by SEND
    # and SEND0 to ask `Extensions.lookup` whether this call site should
    # become a registered extension instead of the normal SEND ritual.
    # v1 limitation: only the *immediate* class-load is recognized.
    # Aliases like `f = File; f.read(...)` go through the normal send
    # ritual because there is no in-scope GETCONST writing R[a].
    def const_class_for_receiver(reg)
      writer = previous_writer_of(reg)
      return nil unless writer
      return nil unless %w[GETCONST GETMCNST].include?(writer[:op])
      writer[:args][1].to_s.sub(/^:/, "")
    end

    private

    # Excel expression for `Editable_R<idx>.to_s`. Ruby's `puts`/`print`
    # call `to_s` on each arg, which for a symbol drops the leading colon
    # (`:foo` → `"foo"`). All other types pass through unchanged.
    def reg_to_s_expr(idx)
      "IF(LEFT(Editable_R#{idx}, 1)=\":\", MID(Editable_R#{idx}, 2, 1000), Editable_R#{idx})"
    end

    def render_puts(dest:, arity:, **)
      n, _ = arity
      clear = del("Clear #{dest}.", link: "{{NAV_REG:#{dest}}}", value: "")
      case n
      when :splat
        [set("Append each value from the splatted array in #{reg_at(dest, 1)} to the `stdout` sheet, each on its own row.", "", link: "{{NAV_STDOUT_NEXT}}"), clear]
      when 0
        [set("Append a blank row to the `stdout` sheet.", "", link: "{{NAV_STDOUT_NEXT}}"), clear]
      when 1
        idx = reg_at(dest, 1).sub(/^R/, "")
        [set("Append a row to the `stdout` sheet with this value:", "=#{reg_to_s_expr(idx)}", link: "{{NAV_STDOUT_NEXT}}"), clear]
      else
        exprs = (1..n).map { |i| reg_to_s_expr(reg_at(dest, i).sub(/^R/, "")) }.join(", ")
        [set("Append #{n} rows to the `stdout` sheet (one per value below):", "=TEXTJOIN(CHAR(10), FALSE, #{exprs})", link: "{{NAV_STDOUT_NEXT}}"), clear]
      end
    end

    def render_print(dest:, arity:, **)
      n, _ = arity
      clear = del("Clear #{dest}.", link: "{{NAV_REG:#{dest}}}", value: "")
      case n
      when :splat
        [set("Append each value from the splatted array in #{reg_at(dest, 1)} to the `stdout` sheet's last row (no new rows).", "", link: "{{NAV_STDOUT_NEXT}}"), clear]
      when 0
        [skip("Do nothing."), clear]
      when 1
        idx = reg_at(dest, 1).sub(/^R/, "")
        [set("Append this value to the `stdout` sheet's last row (no new row):", "=#{reg_to_s_expr(idx)}", link: "{{NAV_STDOUT_NEXT}}"), clear]
      else
        exprs = (1..n).map { |i| reg_to_s_expr(reg_at(dest, i).sub(/^R/, "")) }.join(", ")
        [set("Append the values below (concatenated) to the `stdout` sheet's last row:", "=CONCAT(#{exprs})", link: "{{NAV_STDOUT_NEXT}}"), clear]
      end
    end

    def render_p(dest:, arity:, **)
      n, _ = arity
      case n
      when :splat
        [set("Append the inspect-form of each value from the splatted array in #{reg_at(dest, 1)} to the `stdout` sheet, each on its own row.", "", link: "{{NAV_STDOUT_NEXT}}"),
         set("Put the splatted array in #{dest}.", "", link: "{{NAV_REG:#{dest}}}")]
      when 0
        [skip("Do nothing."),
         del("Clear #{dest}.", link: "{{NAV_REG:#{dest}}}", value: "")]
      when 1
        idx = reg_at(dest, 1).sub(/^R/, "")
        [set("Append a row to the `stdout` sheet with the inspect-form of this value:", "=Editable_R#{idx}", link: "{{NAV_STDOUT_NEXT}}"),
         set("Set #{dest} to the same value.", "", link: "{{NAV_REG:#{dest}}}")]
      else
        [set("Append #{n} rows to the `stdout` sheet (one per value in #{reg_at(dest, 1)}..#{reg_at(dest, n)} as inspect-form).", "", link: "{{NAV_STDOUT_NEXT}}"),
         set("Put those values as an array in #{dest}.", "", link: "{{NAV_REG:#{dest}}}")]
      end
    end

    # `gets` is a *pause* — the CLI owns stdin, the workbook is the runtime.
    # Step 1 has the user paste the sentinel `stdin` into the Exit code
    # cell and save+close the workbook. The watcher (lib/spreadsheet_watcher.rb)
    # treats `Exit_code == "stdin"` as a pause signal: it reads a line from
    # its own `$stdin`, writes it into the next empty Stdin_data cell,
    # clears Exit_code, and reopens the workbook. Step 2 is then a plain
    # Set R[a] that reads the just-written stdin row.
    #
    # Why `Exit_code` is safe to overload: in MRI Ruby `exit "stdin"` raises
    # TypeError (no implicit String→Integer); in stock mruby `exit` doesn't
    # exist. No reachable Ruby `exit N` call can produce a string in this
    # cell, so any non-numeric value is unambiguously a sentinel.
    #
    # Deliberate divergence from MRI: our `gets` returns the line *without*
    # the trailing newline. `gets.chomp` is a no-op on top — still
    # semantically correct.
    #
    # Revisit caveat: COUNTA(Stdin_data) tracks the live cell count, so
    # step 2's value cell always displays the *latest* stdin line. After
    # subsequent `gets` calls, an old gets's step 2 will show the newest
    # input. R[a] holds the literal value pasted at execution time, so
    # program correctness is preserved — only the visual rewinds.
    #
    # The IF guard on COUNTA=0 is load-bearing: Stdin_data spans the whole
    # column (A<first>:A<EXCEL_MAX_ROW>), so `INDEX(Stdin_data, 0)` no
    # longer errors — Excel/LibreOffice treats row 0 as "return the whole
    # column" and implicit-intersects to the formula's row, returning 0 from
    # an empty cell instead of "". Guarding on COUNTA=0 keeps the empty
    # case displaying "" as the user expects.
    # Registered-extension dispatch — the human-ruby analog of mruby's
    # C-extension API. Emits five substeps that mirror the `gets`
    # pause/resume shape but talk to a registry of arbitrary Ruby
    # handlers (lib/extensions/*.rb) instead of stdin.
    #
    #   1. Write the extension kind ("File.read") into the next empty
    #      Extension_kind cell.
    #   2. Write the joined args into the next empty Extension_args cell.
    #   3. Paste the `extension` sentinel into Exit_code; save and CLOSE.
    #      The watcher reads the latest kind/args row, dispatches to the
    #      handler, writes the result into Extension_response (or the
    #      message into Extension_error on failure), clears Exit_code,
    #      reopens.
    #   4. Dynamic error gate. The description and link are formulas
    #      that flip based on whether the watcher wrote into
    #      Extension_error: on success the row reads "No extension error —
    #      continue ↓" with no link; on failure it reads "Extension
    #      failed — open the Crash sheet" with a link to the Crash
    #      sheet. The user follows the link, lands on Crash, clicks
    #      "Clear the CallStack to stop the program" and the program
    #      halts. v1 has no real `rescue` semantics — defer to v2.
    #   5. After reopen, set R[dest] to the response value, with type
    #      coercion driven by `entry.returns` (:string / :integer /
    #      :boolean / :nil).
    #
    # Revisit caveat: each formula uses COUNTA(Extension_kind) to locate
    # "this extension's row". The kind column grows by one per extension,
    # so COUNTA always points at the LATEST row. Re-walking an earlier
    # extension's step 5 will read the newest row's response — same
    # visual rewind as `render_gets` and acceptable for v1.
    def render_extension(entry, dest:)
      dest_n = dest.sub(/^R/, "").to_i
      args_formula = build_extension_args_formula(entry.arity, dest_n)
      kind_text = entry.kind.gsub('"', '""')

      has_error_expr = %{IFERROR(INDEX(Extension_error, COUNTA(Extension_kind)), "")<>""}
      error_desc_branch = %{"4. `#{kind_text}` failed — open the Crash sheet to read the error and halt the program."}
      ok_desc_branch    = %{"4. No extension error — continue to the next step ↓."}
      gate_desc = %{=IF(#{has_error_expr},#{error_desc_branch},#{ok_desc_branch})}
      gate_link = %{=IF(#{has_error_expr},HYPERLINK("#'Crash'!A1","→ Crash sheet"),"")}

      response_expr = build_extension_response_formula(entry.returns)

      [
        set("1. On the `extension` sheet, write the kind into the next empty cell (column A):", entry.kind, link: "{{NAV_EXTENSION_KIND_NEXT}}"),
        set("2. On the `extension` sheet, write the args into the next empty cell (column B):", args_formula, link: "{{NAV_EXTENSION_ARGS_NEXT}}"),
        set("3. Pause for extension — paste the sentinel below into the Exit code cell, then save and CLOSE the workbook. The CLI will run `#{entry.kind}` and write the result back before reopening.", "extension", link: "{{NAV_EXIT}}"),
        set(gate_desc, "", link: gate_link),
        set("5. Set #{dest} to:", response_expr, link: "{{NAV_REG:#{dest}}}")
      ]
    end

    def build_extension_args_formula(arity, dest_n)
      case arity
      when 0
        '""'
      when 1
        "=Editable_R#{dest_n + 1}"
      else
        pieces = (1..arity).map { |i| "Editable_R#{dest_n + i}" }
        "=" + pieces.join(' & "|" & ')
      end
    end

    def build_extension_response_formula(returns)
      latest = "INDEX(Extension_response, COUNTA(Extension_kind))"
      case returns
      when :integer then %{=IFERROR(VALUE(#{latest}), 0)}
      when :boolean then %{=#{latest}="true"}
      when :nil     then '=""'
      else               %{=IF(COUNTA(Extension_response)=0, "", #{latest})}
      end
    end

    def render_gets(dest:, arity:, **)
      [
        set("Pause for stdin — paste the sentinel below into the Exit code cell, then save and CLOSE the workbook. The CLI will prompt you for a line on the terminal and write it back here before reopening.", "stdin", link: "{{NAV_EXIT}}"),
        set("Set #{dest} to:", %{=IF(COUNTA(Stdin_data)=0, "", INDEX(Stdin_data, COUNTA(Stdin_data)))}, link: "{{NAV_REG:#{dest}}}")
      ]
    end

    # `chomp` strips the trailing newline. Our `gets` already returns
    # without one, so the common `gets.chomp` idiom is a no-op in steady
    # state. For values that *do* end in CHAR(10) (e.g. a string literal
    # with `\n`), this strips it. Scalar formula — @-injection safe.
    def render_chomp(dest:, receiver_reg:, **)
      r = (receiver_reg || dest).sub(/^R/, "")
      formula = %{=IF(RIGHT(Editable_R#{r}, 1)=CHAR(10), LEFT(Editable_R#{r}, LEN(Editable_R#{r})-1), Editable_R#{r})}
      [set("Set #{dest} to:", formula, link: "{{NAV_REG:#{dest}}}")]
    end

    # `exit N` ends the program with status N (0 by default). The user
    # writes N into the Exit_code cell on the stdout sheet, then clears
    # the CallStack — same final move as a normal RETURN from main. The
    # CLI's watcher polls that cell and uses it as the process exit code.
    def render_exit(dest:, arity:, **)
      n, _ = arity
      code_value =
        case n
        when 0 then "0"
        when 1 then "=Editable_R#{reg_at(dest, 1).sub(/^R/, '')}"
        else "=Editable_R#{reg_at(dest, 1).sub(/^R/, '')}"
        end
      [
        set("Set the Exit code cell to:", code_value, link: "{{NAV_EXIT}}"),
        del("The program is finished. Stop executing.", link: "{{NAV_CS_ACTIVE_CELLS}}", value: "")
      ]
    end

    def render_rand(dest:, arity:, **)
      n, _ = arity
      return nil unless n == 0 || n == 1
      formula =
        if n == 0
          "=RAND()"
        else
          arg = reg_at(dest, 1).sub(/^R/, "")
          # Coerce the bound to a real number first. Integer literals paste as
          # text, and the raw `n = INT(n)` integer-check compares text "10"
          # against number 10 (FALSE), which wrongly routes to the RAND()*n
          # FLOAT branch — so `rand(10)` returns a non-integer and `guess ==
          # secret` never matches. `IFERROR(VALUE(n), n)` normalizes "10" to 10.
          a = "IFERROR(VALUE(Editable_R#{arg}), Editable_R#{arg})"
          %{=IFERROR(IF(#{a}<=0, RAND(), IF(#{a}=INT(#{a}), RANDBETWEEN(0, #{a}-1), RAND()*#{a})), RAND())}
        end
      [set("Set #{dest} to:", formula, link: "{{NAV_REG:#{dest}}}")]
    end

    def render_to_s(dest:, receiver_reg:, **)
      r = receiver_reg.sub(/^R/, "")
      # Symbols round-trip as `:foo` in registers; Ruby's `to_s` drops the
      # leading colon. `&""` coerces numbers to text so the cell displays
      # as a string regardless of the source.
      formula = %{=IF(LEFT(Editable_R#{r}, 1)=":", MID(Editable_R#{r}, 2, 1000), Editable_R#{r}&"")}
      [set("Set #{dest} to:", formula, link: "{{NAV_REG:#{dest}}}")]
    end

    def render_to_i(dest:, receiver_reg:, **)
      r = receiver_reg.sub(/^R/, "")
      # Ruby's String#to_i and Float#to_i truncate toward zero (not floor):
      # `(-3.7).to_i` is -3, not -4. `TRUNC` matches that. `VALUE` parses
      # numeric strings and round-trips numbers. Non-numeric input yields
      # 0 — Ruby's `"abc".to_i` is 0, so this is the right fallback.
      formula = %{=IFERROR(TRUNC(VALUE(Editable_R#{r})), 0)}
      [set("Set #{dest} to:", formula, link: "{{NAV_REG:#{dest}}}")]
    end

    def render_to_f(dest:, receiver_reg:, **)
      r = receiver_reg.sub(/^R/, "")
      # Ruby's `to_f` returns a Float (e.g. `"3.14".to_f` is 3.14,
      # `"abc".to_f` is 0.0). `VALUE` round-trips numeric input.
      formula = %{=IFERROR(VALUE(Editable_R#{r}), 0)}
      [set("Set #{dest} to:", formula, link: "{{NAV_REG:#{dest}}}")]
    end

    def render_new(dest:, receiver_phrase:, arity:, **)
      a_n = dest.sub(/^R/, "")
      # Class name for the new instance. Pre-step-2 (R[a] = class), the first
      # branch resolves the class's name row directly. Post-step-2 (R[a] =
      # new instance), it falls back to whatever's already in the new heap
      # row's class column — keeping the cell stable on revisit once the
      # user has typed it in.
      class_name_formula = %{=IFERROR(INDEX(ObjectHeap_value, MATCH(Editable_R#{a_n} & "|name", ObjectHeap_lookup_key, 0)), IFERROR(INDEX(ObjectHeap_class, MATCH(Editable_R#{a_n}, ObjectHeap_obj_id, 0)), ""))}
      next_obj_id_formula = %{="obj_" & (1 + MAX(ObjectHeap_obj_id_num))}
      current_max_obj_id_formula = %{="obj_" & MAX(ObjectHeap_obj_id_num)}
      alloc_lines = [
        skip("1. On the next empty row of ObjectHeap, set the following values:", helpers: ["{{SELECT_VALUES}}", "{{NAV_HEAP_NEXT}}", next_obj_id_formula, "(role)", "instance", class_name_formula]),
        set("1a. In column A (obj_id), type:", next_obj_id_formula, link: "{{NAV_HEAP_NEXT_A}}"),
        set("1b. In column B (key), type:", "(role)", link: %{{{NAV_HEAP_LAST_B:"obj_" & MAX(ObjectHeap_obj_id_num)}}}),
        set("1c. In column C (value), type:", "instance", link: %{{{NAV_HEAP_LAST_C:"obj_" & MAX(ObjectHeap_obj_id_num)}}}),
        set("1d. In column D (class), type:", class_name_formula, link: %{{{NAV_HEAP_LAST_D:"obj_" & MAX(ObjectHeap_obj_id_num)}}}),
        set("2. Set #{dest} to (the obj_id you just appended above):", current_max_obj_id_formula, link: "{{NAV_REG:#{dest}}}")
      ]

      send_lines = send_ritual_body(
        receiver_kind: :explicit,
        dest: dest,
        method_sym: ":initialize",
        arg_phrase: { arity: arity, summary: "(constructor args)" },
        start_step: 3
      )

      alloc_lines + send_lines
    end

    # Array length lives in the heap `length` row for the receiver's obj_id.
    # If the receiver isn't a heap object (e.g. an inline String), the
    # MATCH fails and IFERROR falls back to LEN — character count. Scalar
    # INDEX/MATCH over a named range: @-injection safe.
    def render_length(dest:, receiver_reg:, **)
      unless receiver_reg
        return [set("Count the items in the receiver. Put the count in #{dest}.", "", link: "{{NAV_REG:#{dest}}}")]
      end
      r = receiver_reg.sub(/^R/, "")
      heap = %{INDEX(ObjectHeap_value, MATCH(Editable_R#{r} & "|length", ObjectHeap_lookup_key, 0))}
      formula = %{=IFERROR(#{heap}, LEN(Editable_R#{r}))}
      [set("Set #{dest} to:", formula, link: "{{NAV_REG:#{dest}}}")]
    end

    # `arr[i]` reads the heap element row keyed by the index. Out-of-heap
    # receivers (inline String) fall back to a 1-char MID. Scalar lookup.
    # When the immediately preceding opcode is RANGE_INC/RANGE_EXC writing
    # to the arg register, dispatch to the heap slice flow instead.
    def render_aref(dest:, receiver_phrase:, arity:, receiver_reg: nil, **)
      n, _ = arity
      idx = reg_at(dest, 1).sub(/^R/, "")
      if n == 1 && receiver_reg && previous_sets_range?(idx.to_i)
        r = receiver_reg.sub(/^R/, "")
        dest_n = dest.sub(/^R/, "").to_i
        return render_slice(recv_reg: r.to_i, idx_reg: idx.to_i, dest_reg: dest_n)
      end
      if n == 1 && receiver_reg
        r = receiver_reg.sub(/^R/, "")
        heap = %{INDEX(ObjectHeap_value, MATCH(Editable_R#{r} & "|" & Editable_R#{idx}, ObjectHeap_lookup_key, 0))}
        formula = %{=IFERROR(#{heap}, MID(Editable_R#{r}, Editable_R#{idx} + 1, 1))}
        [set("Set #{dest} to:", formula, link: "{{NAV_REG:#{dest}}}")]
      elsif n == 1
        [set("Look up index/key #{reg_at(dest, 1)} in #{receiver_phrase}. Put the value in #{dest}.", "", link: "{{NAV_REG:#{dest}}}")]
      else
        [set("Look up #{receiver_phrase} using the args in #{reg_at(dest, 1)}..#{reg_at(dest, n)}. Put the value in #{dest}.", "", link: "{{NAV_REG:#{dest}}}")]
      end
    end

    def render_aset(dest:, receiver_phrase:, arity:, **)
      n, _ = arity
      if n == 2
        [set("In #{receiver_phrase}, set index/key #{reg_at(dest, 1)} to the value in #{reg_at(dest, 2)}. Then put #{reg_at(dest, 2)} in #{dest}.", "")]
      else
        [set("In #{receiver_phrase}, perform an indexed assignment using the args in #{reg_at(dest, 1)}..#{reg_at(dest, n)}. Then put the assigned value in #{dest}.", "")]
      end
    end

    # `arr << x` on a heap Array: append a new element row keyed by the
    # array's current length, then bump the length cell. Order matters —
    # the new row's key reads the *pre-bump* length, so the bump must be
    # the last step. The receiver register is unchanged (Ruby `<<`
    # returns self), so we don't touch R[a] at the end.
    #
    # If the receiver isn't on the heap (e.g. a String for `str << "x"`),
    # the formula writes a row keyed by 0 under whatever the receiver
    # cell contains — not what String#<< means. Fall back to prose.
    def render_push(dest:, receiver_phrase:, arity:, receiver_reg: nil, **)
      n, _ = arity
      return [set("Append the value in #{reg_at(dest, 1)} to #{receiver_phrase} (push for Array, concat for String). #{dest} still holds the (now-extended) collection.", "")] unless receiver_reg && n == 1

      r = receiver_reg.sub(/^R/, "")
      arg_reg = reg_at(dest, 1).sub(/^R/, "")
      recv_id_expr = "Editable_R#{r}"

      curr_len_expr = %{IFERROR(INDEX(ObjectHeap_value, MATCH(#{recv_id_expr} & "|length", ObjectHeap_lookup_key, 0)), 0)}
      # Stable target length for the bump = element_count after step 1
      # already added the new element row. Using COUNTIF (not curr_len+1)
      # keeps the value cell stable across re-visits so the framework's
      # standard "dest already equals value" idem-skip works correctly.
      target_len_value = %{=COUNTIF(ObjectHeap_obj_id, #{recv_id_expr}) - 1}

      obj_id_cell = "=#{recv_id_expr}"
      key_cell    = "=#{curr_len_expr}"
      val_cell    = "=Editable_R#{arg_reg}"

      [
        skip("1. On the next empty row of ObjectHeap, set the following values (new element):", helpers: ["{{SELECT_VALUES}}", "{{NAV_HEAP_NEXT}}", obj_id_cell, key_cell, val_cell, "Array"]),
        set("1a. In column A (obj_id), type:", obj_id_cell, link: "{{NAV_HEAP_NEXT_A}}"),
        set("1b. In column B (key), type:", key_cell, link: "{{NAV_HEAP_LAST_B:#{recv_id_expr}}}"),
        set("1c. In column C (value), type:", val_cell, link: "{{NAV_HEAP_LAST_C:#{recv_id_expr}}}"),
        set("1d. In column D (class), type:", "Array", link: "{{NAV_HEAP_LAST_D:#{recv_id_expr}}}"),
        set("2. Set the length cell on ObjectHeap to:", target_len_value, link: "{{NAV_HEAP_LENGTH:#{recv_id_expr}}}")
      ]
    end

    def render_each(dest:, receiver_phrase:, **)
      [set("For each item in #{receiver_phrase}, run the block with that item. When all items are done, put the original collection back in #{dest}.", "")]
    end

    def render_map(dest:, receiver_phrase:, **)
      [set("For each item in #{receiver_phrase}, run the block with that item. Collect every block result into a new array. Put the new array in #{dest}.", "", link: "{{NAV_REG:#{dest}}}")]
    end

    def render_select(dest:, receiver_phrase:, **)
      [set("For each item in #{receiver_phrase}, run the block with that item. Keep only the items where the block result is truthy. Put the kept items as a new array in #{dest}.", "", link: "{{NAV_REG:#{dest}}}")]
    end

    def render_reject(dest:, receiver_phrase:, **)
      [set("For each item in #{receiver_phrase}, run the block with that item. Drop the items where the block result is truthy. Put the remaining items as a new array in #{dest}.", "", link: "{{NAV_REG:#{dest}}}")]
    end

    def render_add(dest:, **kwargs); render_arith(dest: dest, sym: "+", excel_op: "+"); end
    def render_sub(dest:, **kwargs); render_arith(dest: dest, sym: "-", excel_op: "-"); end
    def render_mul(dest:, **kwargs); render_arith(dest: dest, sym: "*", excel_op: "*"); end
    def render_div(dest:, **kwargs); render_arith(dest: dest, sym: "/", excel_op: "/"); end
    def render_mod(dest:, **kwargs); render_arith(dest: dest, sym: "%", excel_op: "MOD", function: true); end
    def render_eq(dest:, **kwargs); render_compare(dest: dest, sym: "==", excel_op: "="); end
    def render_neq(dest:, **kwargs); render_compare(dest: dest, sym: "!=", excel_op: "<>"); end
    def render_lt(dest:, **kwargs); render_compare(dest: dest, sym: "<", excel_op: "<"); end
    def render_le(dest:, **kwargs); render_compare(dest: dest, sym: "<=", excel_op: "<="); end
    def render_gt(dest:, **kwargs); render_compare(dest: dest, sym: ">", excel_op: ">"); end
    def render_ge(dest:, **kwargs); render_compare(dest: dest, sym: ">=", excel_op: ">="); end

    # The operator-method forms (SEND :+, :==, …) share the exact formula
    # builders the ADD/EQ/… opcodes use — one source of truth in ArithOps.
    def render_arith(dest:, sym:, excel_op:, function: false)
      rhs = reg_at(dest, 1).sub(/^R/, "")
      [arith_line(dest: dest, rhs_expr: "Editable_R#{rhs}", sym: sym, excel_op: excel_op, function: function)]
    end

    def render_compare(dest:, sym:, excel_op:)
      [compare_line(dest: dest, rhs_reg: reg_at(dest, 1), sym: sym, excel_op: excel_op)]
    end

    def render_find(dest:, receiver_phrase:, **)
      [set("For each item in #{receiver_phrase}, run the block with that item. Stop at the first item whose block result is truthy and put that item in #{dest}. If no item matches, put nil in #{dest}.", "")]
    end
  end
end
