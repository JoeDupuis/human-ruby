module Opcodes
  class Module < Opcode
    handles "MODULE"
    description "Define (or reopen) a module. The outer-scope module is in R[a], the module name is the symbol arg. The resulting module is stored back into R[a]."

    def render
      module_name = args[1].to_s.sub(/^:/, "")
      dest = args[0]
      a_n = dest.sub(/^R/, "")
      key_lit = module_name.gsub('"', '""')

      match_inner = %{MATCH("Module|name|#{key_lit}", ObjectHeap_class_key_value, 0)}
      found_obj_id = %{INDEX(ObjectHeap_obj_id, #{match_inner})}
      next_or_existing = %{=IFERROR(#{found_obj_id}, "obj_" & (1 + MAX(ObjectHeap_obj_id_num)))}

      step2_desc = %{=IFERROR("2. `#{module_name}` is already on ObjectHeap as " & #{found_obj_id} & ". You're done with this opcode.", "2. `#{module_name}` is not on ObjectHeap yet — continue with the next sub-step ↓.")}

      # idem_skip_for_row (lib/spreadsheet_generator.py) finds the col-B
      # "key" cell by a fixed offset from each line's column letter — keep
      # the "In column A/B/C[/D], type:" sub-steps strictly consecutive, in
      # column order, or the heap idempotent-skip targets the wrong cell.
      <<~STEPS.strip
        1. Set #{dest} to:\t#{next_or_existing}\t{{NAV_REG:#{dest}}}
        #{step2_desc}
        3. On the next empty row of ObjectHeap, set the following values:\t\t{{SELECT_VALUES}}\t{{NAV_HEAP_NEXT}}\t=Editable_R#{a_n}\tname\t#{module_name}\tModule
        3a. In column A (obj_id), type:\t=Editable_R#{a_n}\t{{NAV_HEAP_NEXT_A}}
        3b. In column B (key), type:\tname\t{{NAV_HEAP_LAST_B:Editable_R#{a_n}}}
        3c. In column C (value), type:\t#{module_name}\t{{NAV_HEAP_LAST_C:Editable_R#{a_n}}}
        3d. In column D (class), type:\tModule\t{{NAV_HEAP_LAST_D:Editable_R#{a_n}}}
      STEPS
    end
  end
end
