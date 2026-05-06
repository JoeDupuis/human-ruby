module Opcodes
  class Class < Opcode
    handles "CLASS"
    description "Define (or reopen) a class. The outer-scope module is in R[a], the class name is the symbol arg, the optional superclass is in R[a+1]. The resulting class is stored back into R[a]."

    def render
      class_name = args[1].to_s.sub(/^:/, "")
      superclass_reg = reg_at(args[0], 1)
      <<~STEPS.strip
        Define (or reopen) class #{args[1]}:
        1. On ObjectHeap, scan for a row with class = `Class` and a `name` key whose value = `#{class_name}`.
        2. If found, that's the existing class object — reuse its obj_id. Skip to step 5.
        3. Otherwise, read next_obj_id from _Registry. Append rows to ObjectHeap for the new class:
           { obj_id: obj_<n>, class: Class, key: name,       value: #{class_name} }
           { obj_id: obj_<n>, class: Class, key: superclass, value: <obj_id from #{superclass_reg}, or `Object` if nil> }
           { obj_id: obj_<n>, class: Class, key: methods,    value: (empty — METHOD/TDEF ops will fill) }
        4. Increment next_obj_id.
        5. Write the class's obj_id into #{args[0]}.
      STEPS
    end
  end
end
