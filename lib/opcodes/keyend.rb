module Opcodes
  class Keyend < Opcode
    handles "KEYEND"
    description "Sanity-check at end of keyword-args handling: raise ArgumentError if the keyword-args dict still has entries (i.e. the caller passed an unknown keyword)."

    def render
      kw_reg = kwargs_register
      if kw_reg
        formula = %{=IF(COUNTIF(ObjectHeap_obj_id, Editable_R#{kw_reg})>0, "ArgumentError: unknown keyword(s) — see ObjectHeap rows under " & Editable_R#{kw_reg} & ". Stop.", "ok — kwargs dict is empty. Continue.")}
        "Verify the kwargs dict is empty:\t#{formula}"
      else
        "If the keyword-args dict for this frame is not empty, raise ArgumentError (caller passed an unknown keyword). Otherwise do nothing."
      end
    end
  end
end
