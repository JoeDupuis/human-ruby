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

      # idem_skip_for_row (lib/spreadsheet_generator.py) finds the col-B
      # "key" cell by a fixed offset from each line's column letter — keep
      # the "In column A/B/C[/D], type:" sub-steps strictly consecutive, in
      # column order, or the heap idempotent-skip targets the wrong cell.
      <<~STEPS.strip
        1. Set #{dest} to:\t#{next_or_existing}\t{{NAV_REG:#{dest}}}
        #{step2_desc}
        3. On the next empty row of ObjectHeap, set the following values:\t\t{{SELECT_VALUES}}\t{{NAV_HEAP_NEXT}}\t=Editable_R#{a_n}\tname\t#{class_name}\tClass
        3a. In column A (obj_id), type:\t=Editable_R#{a_n}\t{{NAV_HEAP_NEXT_A}}
        3b. In column B (key), type:\tname\t{{NAV_HEAP_LAST_B:Editable_R#{a_n}}}
        3c. In column C (value), type:\t#{class_name}\t{{NAV_HEAP_LAST_C:Editable_R#{a_n}}}
        3d. In column D (class), type:\tClass\t{{NAV_HEAP_LAST_D:Editable_R#{a_n}}}
        4. On the next empty row of ObjectHeap, set the following values:\t\t{{SELECT_VALUES}}\t{{NAV_HEAP_NEXT}}\t=Editable_R#{a_n}\tsuperclass\t#{superclass_value}\tClass
        4a. In column A (obj_id), type:\t=Editable_R#{a_n}\t{{NAV_HEAP_NEXT_A}}
        4b. In column B (key), type:\tsuperclass\t{{NAV_HEAP_LAST_B:Editable_R#{a_n}}}
        4c. In column C (value), type:\t#{superclass_value}\t{{NAV_HEAP_LAST_C:Editable_R#{a_n}}}
        4d. In column D (class), type:\tClass\t{{NAV_HEAP_LAST_D:Editable_R#{a_n}}}
      STEPS
    end
  end
end
