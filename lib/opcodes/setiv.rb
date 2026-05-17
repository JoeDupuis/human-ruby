module Opcodes
  class Setiv < Opcode
    handles "SETIV"
    description "Write the value in the source register into an instance variable on `self` (the current frame's R0). Adds the property if it doesn't already exist on the object."

    def render
      key = args[0]
      src = args[1]
      src_n = src.sub(/^R/, "")
      key_lit = key.to_s.gsub('"', '""')

      match = %{MATCH(Editable_R0 & "|#{key_lit}", ObjectHeap_lookup_key, 0)}
      existing_address = %{ADDRESS(ROW(INDEX(ObjectHeap_obj_id, #{match})), 3, 4, TRUE, "ObjectHeap")}
      existing_or_blank = %{=IFERROR(#{existing_address}, "x")}
      class_lookup = %{=IFERROR(INDEX(ObjectHeap_class, MATCH(Editable_R0, ObjectHeap_obj_id, 0)), "")}

      r0_value_cell = reg_value_or_hint("R0")
      src_value_cell = reg_value_or_hint(src)
      src_expr = reg_value_or_hint_expr(src)

      step1_desc = %{=IFERROR("1. A row for #{key} on `self` already exists at " & #{existing_address} & " — jump to that cell and overwrite its value with " & #{src_expr} & ". Done.", "1. No existing row for #{key} on `self` — continue with the next sub-step ↓.")}

      # idem_skip_for_row (lib/spreadsheet_generator.py) finds the col-B
      # "key" cell by a fixed offset from each line's column letter — keep
      # the "In column A/B/C[/D], type:" sub-steps strictly consecutive, in
      # column order, or the heap idempotent-skip targets the wrong cell.
      <<~STEPS.strip
        #{step1_desc}\t#{existing_or_blank}
        2. On the next empty row of ObjectHeap, set the following values:\t\t{{SELECT_VALUES}}\t{{NAV_HEAP_NEXT}}\t#{r0_value_cell}\t#{key}\t#{src_value_cell}\t#{class_lookup}
        2a. In column A (obj_id), type:\t#{r0_value_cell}\t{{NAV_HEAP_NEXT_A}}
        2b. In column B (key), type:\t#{key}\t{{NAV_HEAP_LAST_B:Editable_R0}}
        2c. In column C (value), type:\t#{src_value_cell}\t{{NAV_HEAP_LAST_C:Editable_R0}}
        2d. In column D (class), type:\t#{class_lookup}\t{{NAV_HEAP_LAST_D:Editable_R0}}
      STEPS
    end
  end
end
