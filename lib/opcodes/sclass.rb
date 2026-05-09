module Opcodes
  class Sclass < Opcode
    handles "SCLASS"
    description "Replace R[a] with the singleton class of the value currently there. Used by `class << obj` and to add singleton methods."

    def render
      <<~STEPS.strip
        Replace #{args[0]} with the singleton class of the object it currently holds:
        1. Read the obj_id from #{args[0]}.
        2. On ObjectHeap, look for a row with class = `Class` and key = `singleton_of` whose value matches that obj_id.
        3. If found, reuse its obj_id; otherwise append a row: { class: Class, key: singleton_of, value: <obj_id from #{args[0]}> } using next_obj_id from _Registry. (Method rows are added later, one per method, by METHOD/SDEF ops.)
        4. Write the singleton class's obj_id back into #{args[0]}.
      STEPS
    end
  end
end
