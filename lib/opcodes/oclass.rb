module Opcodes
  class Oclass < Opcode
    handles "OCLASS"
    description "Load the `::Object` class (the root class of the class hierarchy) into R[a]."

    def render
      dest = args[0]
      a_n = dest.sub(/^R/, "")

      match_inner = %{MATCH("Class|name|Object", ObjectHeap_class_key_value, 0)}
      found_obj_id = %{INDEX(ObjectHeap_obj_id, #{match_inner})}
      next_or_existing = %{=IFERROR(#{found_obj_id}, "obj_" & (1 + MAX(ObjectHeap_obj_id_num)))}

      step2_desc = %{=IFERROR("2. `Object` is already on ObjectHeap as " & #{found_obj_id} & ". You're done with this opcode.", "2. `Object` is not on ObjectHeap yet — continue with the next sub-step ↓.")}

      [
        set("1. Set #{dest} to:", next_or_existing, link: "{{NAV_REG:#{dest}}}"),
        skip(step2_desc),
        skip("3. On the next empty row of ObjectHeap, set the following values:", helpers: ["{{SELECT_VALUES}}", "{{NAV_HEAP_NEXT}}", "=Editable_R#{a_n}", "name", "Object", "Class"]),
        set("3a. In column A (obj_id), type:", "=Editable_R#{a_n}", link: "{{NAV_HEAP_NEXT_A}}"),
        set("3b. In column B (key), type:", "name", link: "{{NAV_HEAP_LAST_B:Editable_R#{a_n}}}"),
        set("3c. In column C (value), type:", "Object", link: "{{NAV_HEAP_LAST_C:Editable_R#{a_n}}}"),
        set("3d. In column D (class), type:", "Class", link: "{{NAV_HEAP_LAST_D:Editable_R#{a_n}}}"),
      ]
    end
  end
end
