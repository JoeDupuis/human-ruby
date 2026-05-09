module Opcodes
  class Karg < Opcode
    handles "KARG"
    description "Pull a value out of the keyword-args dict by name and remove that key. Used to bind named keyword params to their local register."

    def render
      kw_reg = kwargs_register
      key_lit = args[1].to_s.gsub('"', '""')
      if kw_reg
        line1 = "Set #{args[0]} to:\t=INDEX(ObjectHeap_value, MATCH(Editable_R#{kw_reg} & \"|#{key_lit}\", ObjectHeap_lookup_key, 0))"
        line2 = "On ObjectHeap, find the row matching obj_id R#{kw_reg} and key #{args[1]}. Clear columns A, C, D — that kwarg has been consumed."
        [line1, line2].join("\n")
      else
        "Look up #{args[1]} in this frame's keyword-args dict. Copy its value into #{args[0]} and remove that entry from the dict."
      end
    end
  end
end
