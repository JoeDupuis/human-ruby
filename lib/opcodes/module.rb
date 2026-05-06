module Opcodes
  class Module < Opcode
    handles "MODULE"
    description "Define (or reopen) a module. The outer-scope module is in R[a], the module name is the symbol arg. The resulting module is stored back into R[a]."

    def render
      module_name = args[1].to_s.sub(/^:/, "")
      <<~STEPS.strip
        Define (or reopen) module #{args[1]}:
        1. On ObjectHeap, scan for a row with class = `Module` and a `name` key whose value = `#{module_name}`.
        2. If found, that's the existing module object — reuse its obj_id. Skip to step 5.
        3. Otherwise, read next_obj_id from _Registry. Append rows to ObjectHeap:
           { obj_id: obj_<n>, class: Module, key: name,    value: #{module_name} }
           { obj_id: obj_<n>, class: Module, key: methods, value: (empty) }
        4. Increment next_obj_id.
        5. Write the module's obj_id into #{args[0]}.
      STEPS
    end
  end
end
