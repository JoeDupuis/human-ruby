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
        desc2 = %{=IFERROR("Clear cells A, B, C of row " & #{row_expr} & " on ObjectHeap.", "(no row matching #{args[1]} on ObjectHeap)")}
        link2 = %{=IFERROR(HYPERLINK("#ObjectHeap!A" & #{row_expr} & ":C" & #{row_expr}, "→ A:C of row " & #{row_expr}), "(row not found)")}
        [
          set("Set #{args[0]} to:", "=INDEX(ObjectHeap_value, #{lookup})", link: "{{NAV_REG:#{args[0]}}}"),
          del(desc2, link: link2, value: "")
        ]
      else
        [set("Look up #{args[1]} in this frame's keyword-args dict. Set #{args[0]} to its value and remove that entry from the dict.", "", link: "{{NAV_REG:#{args[0]}}}")]
      end
    end
  end
end
