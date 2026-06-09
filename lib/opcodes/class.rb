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

      step2_desc = %{=IFERROR("2. `#{class_name}` is already on ObjectHeap as " & #{found_obj_id} & ". You're done with this opcode.", "2. `#{class_name}` is not on ObjectHeap yet — continue with the next sub-step ↓.")}

      [
        set("1. Set #{dest} to:", next_or_existing, link: "{{NAV_REG:#{dest}}}"),
        skip(step2_desc),
        skip("3. On the next empty row of ObjectHeap, set the following values:", helpers: ["{{SELECT_VALUES}}", "{{NAV_HEAP_NEXT}}", "=Editable_R#{a_n}", "name", class_name, "Class"]),
        set("3a. In column A (obj_id), type:", "=Editable_R#{a_n}", link: "{{NAV_HEAP_NEXT_A}}"),
        set("3b. In column B (key), type:", "name", link: "{{NAV_HEAP_LAST_B:Editable_R#{a_n}}}"),
        set("3c. In column C (value), type:", class_name, link: "{{NAV_HEAP_LAST_C:Editable_R#{a_n}}}"),
        set("3d. In column D (class), type:", "Class", link: "{{NAV_HEAP_LAST_D:Editable_R#{a_n}}}"),
        skip("4. On the next empty row of ObjectHeap, set the following values:", helpers: ["{{SELECT_VALUES}}", "{{NAV_HEAP_NEXT}}", "=Editable_R#{a_n}", "superclass", superclass_value, "Class"]),
        set("4a. In column A (obj_id), type:", "=Editable_R#{a_n}", link: "{{NAV_HEAP_NEXT_A}}"),
        set("4b. In column B (key), type:", "superclass", link: "{{NAV_HEAP_LAST_B:Editable_R#{a_n}}}"),
        set("4c. In column C (value), type:", superclass_value, link: "{{NAV_HEAP_LAST_C:Editable_R#{a_n}}}"),
        set("4d. In column D (class), type:", "Class", link: "{{NAV_HEAP_LAST_D:Editable_R#{a_n}}}"),
      ]
    end
  end
end
