module Opcodes
  class Enter < Opcode
    handles "ENTER"
    description "Frame entry: validate the incoming argument count against the method signature and slot args into the local-variable registers. The 8-tuple req:opt:rest:post:key:kdict:block:noblock matches mruby's aspec — required positionals, optional positionals, has-rest flag, post-rest required positionals, keyword count, has-kwrest flag, has-block flag, no-block marker."

    def render
      sig = parse_signature(args[0])

      if all_zero?(sig)
        return entry_check_formula(expected: 0, ok_text: "argc OK (0). No parameters. Advance.", strict: true)
      end

      expected = sig[:req] + sig[:post]
      strict = sig[:opt].zero? && sig[:rest].zero?
      slot_text = slot_summary(sig)
      ok_lines = ["argc OK (#{expected} required). Slots: #{slot_text}."]
      ok_lines << "Optional defaults follow as JMP/MOVE ops; just walk them." if sig[:opt] > 0
      ok_lines << "Keyword args get pulled out by KEY_P/KARG ops below." if sig[:key] > 0 || sig[:kdict] > 0
      ok_lines << "Advance."
      entry_check_formula(expected: expected, ok_text: ok_lines.join(" "), strict: strict)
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
      caller_match = "MATCH(MAX(CallStack_frame_id)-1, CallStack_frame_id, 0)"
      caller_irep = "INDEX(CallStack_irep, #{caller_match})"
      caller_parked = "INDEX(CallStack_parked_at, #{caller_match})"
      send_row = %(VLOOKUP(#{caller_irep} & "|" & (#{caller_parked} - 1), Registry_StepRows, 2, FALSE))
      %(INDIRECT("'irep_" & #{caller_irep} & "'!F" & #{send_row}))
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

    def slot_summary(sig)
      bits = []
      bits << "#{sig[:req]} required" if sig[:req] > 0
      bits << "#{sig[:opt]} optional" if sig[:opt] > 0
      bits << "rest splat" if sig[:rest] > 0
      bits << "#{sig[:post]} post-rest required" if sig[:post] > 0
      bits << "#{sig[:key]} keyword" if sig[:key] > 0
      bits << "kwrest hash" if sig[:kdict] > 0
      bits << "block" if sig[:block] > 0
      bits.empty? ? "(none)" : bits.join(", ")
    end
  end
end
