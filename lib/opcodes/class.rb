module Opcodes
  class Class < Opcode
    handles "CLASS"
    description "Define (or reopen) a class. The outer-scope module is in R[a], the class name is the symbol arg, the optional superclass is in R[a+1]. The resulting class is stored back into R[a]."

    def render
      class_name = args[1].to_s.sub(/^:/, "")
      dest = args[0]
      a_n = dest.sub(/^R/, "")
      sup_n = reg_at(dest, 1).sub(/^R/, "")
      key_lit = class_name.gsub('"', '""')

      match_inner = %{MATCH("Class|name|#{key_lit}", ObjectHeap_class_key_value, 0)}
      found_obj_id = %{INDEX(ObjectHeap_obj_id, #{match_inner})}
      next_or_existing = %{=IFERROR(#{found_obj_id}, "obj_" & (1 + MAX(ObjectHeap_obj_id_num)))}
      superclass_value = %{=IF(OR(ISBLANK(Editable_R#{sup_n}), Editable_R#{sup_n}="nil"), "Object", Editable_R#{sup_n})}

      step3_desc = %{=IFERROR("3. `#{class_name}` is already on ObjectHeap as " & #{found_obj_id} & ". You're done with this opcode.", "3. `#{class_name}` is not on ObjectHeap yet — continue with the next sub-step ↓.")}

      <<~STEPS.strip
        1. Define class `#{class_name}`.
        2. Set #{dest} to:\t#{next_or_existing}
        #{step3_desc}
        4. On the next empty row of ObjectHeap, set the following values:\t\t=Editable_R#{a_n}\tname\t#{class_name}\tClass
        4a. In column A (obj_id), type:\t=Editable_R#{a_n}
        4b. In column B (key), type:\tname
        4c. In column C (value), type:\t#{class_name}
        4d. In column D (class), type:\tClass
        5. On the next empty row of ObjectHeap, set the following values:\t\t=Editable_R#{a_n}\tsuperclass\t#{superclass_value}\tClass
        5a. In column A (obj_id), type:\t=Editable_R#{a_n}
        5b. In column B (key), type:\tsuperclass
        5c. In column C (value), type:\t#{superclass_value}
        5d. In column D (class), type:\tClass
      STEPS
    end
  end
end
