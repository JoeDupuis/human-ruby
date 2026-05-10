module Opcodes
  class KeyP < Opcode
    handles "KEY_P"
    description "Test whether the keyword-args dict in the current frame contains a given key. Stores true/false in R[a]."

    def render
      kw_reg = kwargs_register
      key_lit = args[1].to_s.gsub('"', '""')
      if kw_reg
        "Set #{args[0]} to:\t=ISNUMBER(MATCH(Editable_R#{kw_reg} & \"|#{key_lit}\", ObjectHeap_lookup_key, 0))\t{{NAV_REG:#{args[0]}}}"
      else
        "Check whether the keyword-args dict for this frame contains the key #{args[1]}. Set #{args[0]} to true or false accordingly.\t\t{{NAV_REG:#{args[0]}}}"
      end
    end
  end
end
