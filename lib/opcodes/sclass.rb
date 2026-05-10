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

      step3_desc = %{=IFERROR("3. The singleton class of the object in #{dest} is already on ObjectHeap as " & #{found_obj_id} & ". You're done with this opcode.", "3. The singleton class of the object in #{dest} is not on ObjectHeap yet — continue with the next sub-step ↓.")}

      <<~STEPS.strip
        1. Compute the singleton class of the object in #{dest} and store it back in #{dest}.
        2. Set #{dest} to:\t#{next_or_existing}
        #{step3_desc}
        4. On the next empty row of ObjectHeap, set the following values:\t\t=Editable_R#{a_n}\tsingleton_of\t=Editable_R#{a_n}\tClass
        4a. In column A (obj_id), type:\t=Editable_R#{a_n}
        4b. In column B (key), type:\tsingleton_of
        4c. In column C (value), type:\t=Editable_R#{a_n}
        4d. In column D (class), type:\tClass
      STEPS
    end
  end
end
