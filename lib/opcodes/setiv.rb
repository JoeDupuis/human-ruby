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

      step1_desc = %{=IFERROR("1. A row for #{key} on `self` already exists at " & #{existing_address} & " — jump to that cell and overwrite its value with =Editable_R#{src_n}. Done.", "1. No existing row for #{key} on `self` — continue with the next sub-step ↓.")}

      <<~STEPS.strip
        Write instance variable #{key} on `self`:
        #{step1_desc}\t#{existing_or_blank}
        2. On the next empty row of ObjectHeap, set the following values:\t\t=Editable_R0\t#{key}\t=Editable_R#{src_n}\t#{class_lookup}
        2a. In column A (obj_id), type:\t=Editable_R0
        2b. In column B (key), type:\t#{key}
        2c. In column C (value), type:\t=Editable_R#{src_n}
        2d. In column D (class), type:\t#{class_lookup}
      STEPS
    end
  end
end
