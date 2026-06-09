module Opcodes
  class Keyend < Opcode
    handles "KEYEND"
    description "Sanity-check at end of keyword-args handling: raise ArgumentError if the keyword-args dict still has entries (i.e. the caller passed an unknown keyword)."

    def render
      kw_reg = kwargs_register
      if kw_reg
        [skip(%{=IF(COUNTIF(ObjectHeap_obj_id, Editable_R#{kw_reg})>0, "ArgumentError: unknown keyword left in the kwargs dict. Stop.", "Continue to the next step.")})]
      else
        [skip("If the keyword-args dict for this frame is not empty, raise ArgumentError (caller passed an unknown keyword). Otherwise do nothing.")]
      end
    end
  end
end
