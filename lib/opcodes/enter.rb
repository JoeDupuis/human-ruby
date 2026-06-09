module Opcodes
  class Enter < Opcode
    handles "ENTER"
    description "Frame entry: validate the incoming argument count against the method signature and slot args into the local-variable registers. The 8-tuple req:opt:rest:post:key:kdict:block:noblock matches mruby's aspec — required positionals, optional positionals, has-rest flag, post-rest required positionals, keyword count, has-kwrest flag, has-block flag, no-block marker."

    def render
      sig = parse_signature(args[0])
      ok_text = "Argument check ok! Continue with the next step."

      if all_zero?(sig)
        # The entry check is a decide/validate no-op (the IF resolves to
        # either the OK sentence or the ArgumentError sentence the user
        # reads), so it is a purple skip.
        return [skip(entry_check_formula(expected: 0, ok_text: ok_text, strict: true))]
      end

      expected = sig[:req] + sig[:post]
      strict = sig[:opt].zero? && sig[:rest].zero?
      header = skip(entry_check_formula(expected: expected, ok_text: ok_text, strict: strict))

      steps = [header]
      if sig[:key] > 0 || sig[:kdict] > 0
        kw_reg = sig[:req] + sig[:opt] + sig[:rest] + sig[:post] + 1
        steps << set("Set R#{kw_reg} to:", %{="kwargs_" & MAX(CallStack_frame_id)}, link: "{{NAV_REG:R#{kw_reg}}}")
      end
      steps
    end

    private

    def entry_check_formula(expected:, ok_text:, strict:)
      argc_expr = caller_argc_expr
      ok_lit = excel_string(ok_text)
      cmp = strict ? "=" : ">="
      err_prefix = excel_string("ArgumentError: wrong number of arguments (given ")
      err_middle = excel_string(", expected #{expected}). Stop.")
      "=IF(IFERROR(#{argc_expr}, -1) #{cmp} #{expected}, " \
        "#{ok_lit}, " \
        "#{err_prefix} & TEXT(IFERROR(#{argc_expr}, \"?\"), \"0\") & #{err_middle})"
    end

    def caller_argc_expr
      # Caller = the second-largest ready frame_id (active is the largest).
      # `MAX(frame_id)-1` would assume consecutive ids; monotonic frame_ids
      # break that (e.g. active=7 with caller=0 after several pop/push cycles).
      # `LARGE(ready_fid, 2)` finds the caller by stack position regardless
      # of id arithmetic. Single-range LARGE is openpyxl-safe (no _xlfn).
      caller_match = "MATCH(LARGE(CallStack_ready_fid, 2), CallStack_frame_id, 0)"
      caller_irep = "INDEX(CallStack_irep, #{caller_match})"
      caller_parked = "INDEX(CallStack_parked_at, #{caller_match})"
      send_row = %(VLOOKUP(#{caller_irep} & "|" & (#{caller_parked} - 1), Registry_StepRows, 2, FALSE))
      %(INDIRECT("'irep_" & #{caller_irep} & "'!{{ARGC_COL}}" & #{send_row}))
    end

    def excel_string(s)
      '"' + s.to_s.gsub('"', '""') + '"'
    end

    def parse_signature(text)
      parts = text.to_s.split(":").map(&:to_i)
      parts << 0 while parts.length < 8
      {
        req:     parts[0],
        opt:     parts[1],
        rest:    parts[2],
        post:    parts[3],
        key:     parts[4],
        kdict:   parts[5],
        block:   parts[6],
        noblock: parts[7]
      }
    end

    def all_zero?(sig)
      sig.values.all?(&:zero?)
    end
  end
end
