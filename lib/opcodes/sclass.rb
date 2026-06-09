module Opcodes
  class Sclass < Opcode
    handles "SCLASS"
    description "Replace R[a] with the singleton class of the value currently there. Used by `class << obj` and to add singleton methods."

    def render
      dest = args[0]
      a_n = dest.sub(/^R/, "")

      match_inner = %{MATCH("Class|singleton_of|" & Editable_R#{a_n}, ObjectHeap_class_key_value, 0)}
      found_obj_id = %{INDEX(ObjectHeap_obj_id, #{match_inner})}
      next_or_existing = %{=IFERROR(#{found_obj_id}, "obj_" & (1 + MAX(ObjectHeap_obj_id_num)))}

      step2_desc = %{=IFERROR("2. The singleton class of the object in #{dest} is already on ObjectHeap as " & #{found_obj_id} & ". You're done with this opcode.", "2. The singleton class of the object in #{dest} is not on ObjectHeap yet — continue with the next sub-step ↓.")}

      [
        set("1. Set #{dest} to:", next_or_existing, link: "{{NAV_REG:#{dest}}}"),
        skip(step2_desc),
        skip("3. On the next empty row of ObjectHeap, set the following values:", helpers: ["{{SELECT_VALUES}}", "{{NAV_HEAP_NEXT}}", "=Editable_R#{a_n}", "singleton_of", "=Editable_R#{a_n}", "Class"]),
        set("3a. In column A (obj_id), type:", "=Editable_R#{a_n}", link: "{{NAV_HEAP_NEXT_A}}"),
        set("3b. In column B (key), type:", "singleton_of", link: "{{NAV_HEAP_LAST_B:Editable_R#{a_n}}}"),
        set("3c. In column C (value), type:", "=Editable_R#{a_n}", link: "{{NAV_HEAP_LAST_C:Editable_R#{a_n}}}"),
        set("3d. In column D (class), type:", "Class", link: "{{NAV_HEAP_LAST_D:Editable_R#{a_n}}}"),
      ]
    end
  end
end
