module Opcodes
  class Getiv < Opcode
    handles "GETIV"
    description "Read an instance variable from `self` (the current frame's R0) into the target register. If the property is unset, the value is nil."

    def render
      dest = args[0]
      key = args[1]
      key_lit = key.to_s.gsub('"', '""')

      formula = %{=IFERROR(INDEX(ObjectHeap_value, MATCH(Editable_R0 & "|#{key_lit}", ObjectHeap_lookup_key, 0)), "nil")}

      [set("Set #{dest} to (the value of #{key} on `self`):", formula, link: "{{NAV_REG:#{dest}}}")]
    end
  end
end
