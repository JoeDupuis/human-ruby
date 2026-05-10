module Opcodes
  class Getconst < Opcode
    handles "GETCONST"
    description "Read a constant by name (using normal Ruby constant lookup) into the target register."

    def render
      const_name = args[1].to_s
      key_lit = const_name.gsub('"', '""')
      dest = args[0]

      class_lookup = %{INDEX(ObjectHeap_obj_id, MATCH("Class|name|#{key_lit}", ObjectHeap_class_key_value, 0))}
      module_lookup = %{INDEX(ObjectHeap_obj_id, MATCH("Module|name|#{key_lit}", ObjectHeap_class_key_value, 0))}
      formula = %{=IFERROR(#{class_lookup}, IFERROR(#{module_lookup}, "(constant `#{const_name}` not found on ObjectHeap)"))}

      "Set #{dest} to the obj_id of `#{const_name}`:\t#{formula}"
    end
  end
end
