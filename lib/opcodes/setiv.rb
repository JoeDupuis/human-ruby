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
      class_lookup = %{=IFERROR(INDEX(ObjectHeap_class, MATCH(Editable_R0, ObjectHeap_obj_id, 0)), "")}

      r0_value_cell = reg_value_or_hint("R0")
      src_value_cell = reg_value_or_hint(src)
      src_expr = reg_value_or_hint_expr(src)

      step1_desc = %{=IFERROR("1. A row for #{key} on `self` already exists at " & #{existing_address} & " — jump to that cell and overwrite its value with " & #{src_expr} & ". Done.", "1. No existing row for #{key} on `self` — continue with the next sub-step ↓.")}

      [
        skip(step1_desc),
        skip("2. On the next empty row of ObjectHeap, set the following values:", helpers: ["{{SELECT_VALUES}}", "{{NAV_HEAP_NEXT}}", r0_value_cell, key, src_value_cell, class_lookup]),
        set("2a. In column A (obj_id), type:", r0_value_cell, link: "{{NAV_HEAP_NEXT_A}}"),
        set("2b. In column B (key), type:", key, link: "{{NAV_HEAP_LAST_B:Editable_R0}}"),
        set("2c. In column C (value), type:", src_value_cell, link: "{{NAV_HEAP_LAST_C:Editable_R0}}"),
        set("2d. In column D (class), type:", class_lookup, link: "{{NAV_HEAP_LAST_D:Editable_R0}}"),
      ]
    end
  end
end
