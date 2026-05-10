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
      existing_or_blank = %{=IFERROR(#{existing_address}, "")}
      class_lookup = %{=IFERROR(INDEX(ObjectHeap_class, MATCH(Editable_R0, ObjectHeap_obj_id, 0)), "")}

      r0_value_cell = reg_value_or_hint("R0")
      src_value_cell = reg_value_or_hint(src)
      src_expr = reg_value_or_hint_expr(src)

      step2_desc = %{=IFERROR("2. A row for #{key} on `self` already exists at " & #{existing_address} & " — jump to that cell and overwrite its value with " & #{src_expr} & ". Done.", "2. No existing row for #{key} on `self` — continue with the next sub-step ↓.")}

      <<~STEPS.strip
        1. Write the value in #{src} into instance variable #{key} on `self`.
        #{step2_desc}\t#{existing_or_blank}
        3. On the next empty row of ObjectHeap, set the following values:\t\t#{r0_value_cell}\t#{key}\t#{src_value_cell}\t#{class_lookup}
        3a. In column A (obj_id), type:\t#{r0_value_cell}
        3b. In column B (key), type:\t#{key}
        3c. In column C (value), type:\t#{src_value_cell}
        3d. In column D (class), type:\t#{class_lookup}
      STEPS
    end
  end
end
