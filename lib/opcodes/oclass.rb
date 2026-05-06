module Opcodes
  class Oclass < Opcode
    handles "OCLASS"
    description "Load the `::Object` class (the root class of the class hierarchy) into R[a]."

    def render
      "Put the `::Object` class's obj_id in #{args[0]}. (ObjectHeap holds it as a `Class:Object` row — if it's not there yet, append one now: { obj_id: <next>, class: Class, key: name, value: Object }, and remember its obj_id for future lookups.)"
    end
  end
end
