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

      # idem_skip_for_row (lib/spreadsheet_generator.py) finds the col-B
      # "key" cell by a fixed offset from each line's column letter — keep
      # the "In column A/B/C[/D], type:" sub-steps strictly consecutive, in
      # column order, or the heap idempotent-skip targets the wrong cell.
      <<~STEPS.strip
        1. Set #{dest} to:\t#{next_or_existing}\t{{NAV_REG:#{dest}}}
        #{step2_desc}
        3. On the next empty row of ObjectHeap, set the following values:\t\t{{SELECT_VALUES}}\t{{NAV_HEAP_NEXT}}\t=Editable_R#{a_n}\tsingleton_of\t=Editable_R#{a_n}\tClass
        3a. In column A (obj_id), type:\t=Editable_R#{a_n}\t{{NAV_HEAP_NEXT_A}}
        3b. In column B (key), type:\tsingleton_of\t{{NAV_HEAP_LAST_B:Editable_R#{a_n}}}
        3c. In column C (value), type:\t=Editable_R#{a_n}\t{{NAV_HEAP_LAST_C:Editable_R#{a_n}}}
        3d. In column D (class), type:\tClass\t{{NAV_HEAP_LAST_D:Editable_R#{a_n}}}
      STEPS
    end
  end
end
