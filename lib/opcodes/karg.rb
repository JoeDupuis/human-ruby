module Opcodes
  class Karg < Opcode
    handles "KARG"
    description "Pull a value out of the keyword-args dict by name and remove that key. Used to bind named keyword params to their local register."

    def render
      kw_reg = kwargs_register
      key_lit = args[1].to_s.gsub('"', '""')
      if kw_reg
        lookup = %{MATCH(Editable_R#{kw_reg} & "|#{key_lit}", ObjectHeap_lookup_key, 0)}
        row_expr = %{ROW(INDEX(ObjectHeap_lookup_key, #{lookup}))}
        line1 = %{Set #{args[0]} to:\t=INDEX(ObjectHeap_value, #{lookup})\t{{NAV_REG:#{args[0]}}}}
        desc2 = %{=IFERROR("On ObjectHeap, clear columns A, B, C of row " & #{row_expr} & " — that kwarg has been consumed.", "(no row matching #{args[1]} on ObjectHeap)")}
        link2 = %{=IFERROR(HYPERLINK("#ObjectHeap!A" & #{row_expr}, "→ row " & #{row_expr}), "(row not found)")}
        line2 = "#{desc2}\t#{link2}"
        [line1, line2].join("\n")
      else
        "Look up #{args[1]} in this frame's keyword-args dict. Copy its value into #{args[0]} and remove that entry from the dict.\t\t{{NAV_REG:#{args[0]}}}"
      end
    end
  end
end
