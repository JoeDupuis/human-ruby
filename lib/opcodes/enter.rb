module Opcodes
  class Enter < Opcode
    handles "ENTER"
    description "Frame entry: validate the incoming argument count against the method signature and slot args into the local-variable registers. The 8-tuple n:m:o:r:m2:k:d:b encodes: required-before, post-required, optional, has-rest, post-required-after-rest, keyword count, has-keyword-rest, has-block."

    def render
      sig = parse_signature(args[0])
      params = build_param_list(sig)
      total = params[:total_required]

      if all_zero?(sig)
        return entry_check_formula(expected: 0, ok_text: "argc OK (0). No parameters. Advance.", strict: true)
      end

      slot_text = slot_summary(params)
      ok_lines = ["argc OK (#{total}). Slots: #{slot_text} (already populated by SEND).", "Advance."]
      if sig[:o] > 0
        ok_lines << "Optional defaults follow as JMPNIL ops; just walk them."
      end
      ok_text = ok_lines.join(" ")
      strict = sig[:r].zero? && sig[:d].zero?
      entry_check_formula(expected: total, ok_text: ok_text, strict: strict)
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
        n: parts[0], m: parts[1], o: parts[2], r: parts[3],
        m2: parts[4], k: parts[5], d: parts[6], b: parts[7]
      }
    end

    def all_zero?(sig)
      sig.values.all?(&:zero?)
    end

    def build_param_list(sig)
      slots = []
      reg = 1
      params = { required: [], optional: [], rest: nil, post: [], kwargs: [], kwrest: nil, block: nil }

      sig[:n].times do
        params[:required] << { reg: reg, label: label_for(reg) }
        reg += 1
      end
      sig[:m].times do
        params[:required] << { reg: reg, label: label_for(reg) }
        reg += 1
      end
      sig[:o].times do
        params[:optional] << { reg: reg, label: label_for(reg) }
        reg += 1
      end
      if sig[:r] > 0
        params[:rest] = { reg: reg, label: label_for(reg) }
        reg += 1
      end
      sig[:m2].times do
        params[:post] << { reg: reg, label: label_for(reg) }
        reg += 1
      end
      sig[:k].times do
        params[:kwargs] << { reg: reg, label: label_for(reg) }
        reg += 1
      end
      if sig[:d] > 0
        params[:kwrest] = { reg: reg, label: label_for(reg) }
        reg += 1
      end
      if sig[:b] > 0
        params[:block] = { reg: reg, label: label_for(reg) }
        reg += 1
      end

      params[:total_required] = sig[:n] + sig[:m] + sig[:m2] + sig[:k]
      params
    end

    def label_for(reg)
      name = local_vars[reg.to_s] || local_vars[reg]
      name && !name.to_s.empty? ? "R#{reg} (#{name})" : "R#{reg}"
    end

    def describe_expected(sig, params)
      bits = []
      req = params[:required].map { |p| p[:label] }
      bits << "#{req.length} required (#{req.join(', ')})" unless req.empty?
      opt = params[:optional].map { |p| p[:label] }
      bits << "#{opt.length} optional (#{opt.join(', ')})" unless opt.empty?
      bits << "rest splat #{params[:rest][:label]}" if params[:rest]
      post = params[:post].map { |p| p[:label] }
      bits << "#{post.length} post-rest required (#{post.join(', ')})" unless post.empty?
      kw = params[:kwargs].map { |p| p[:label] }
      bits << "#{kw.length} keyword (#{kw.join(', ')})" unless kw.empty?
      bits << "kwrest #{params[:kwrest][:label]}" if params[:kwrest]
      bits << "block #{params[:block][:label]}" if params[:block]
      bits.join("; ")
    end

    def rest_label(params)
      params[:rest] ? params[:rest][:label] : "n/a"
    end

    def slot_summary(params)
      slots = []
      slots.concat(params[:required])
      slots.concat(params[:optional])
      slots << params[:rest] if params[:rest]
      slots.concat(params[:post])
      slots.concat(params[:kwargs])
      slots << params[:kwrest] if params[:kwrest]
      slots << params[:block] if params[:block]
      slots.map { |p| p[:label] }.join(", ")
    end
  end
end
