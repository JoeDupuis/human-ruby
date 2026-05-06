module Opcodes
  class Setiv < Opcode
    handles "SETIV"
    description "Write the value in the source register into an instance variable on `self` (the current frame's R0). Adds the property if it doesn't already exist on the object."

    def render
      key = args[0]
      <<~STEPS.strip
        Write instance variable #{key}:
        1. Read R0 — that's `self`'s obj_id (e.g. obj_3).
        2. On ObjectHeap, scan for the row where obj_id matches that value AND key = `#{key}`.
        3. If a matching row exists, navigate to its `value` cell (use the cell_ref column to confirm the coordinate) and write the value from #{args[1]}.
        4. If no matching row exists, append a new row at the bottom of ObjectHeap: { obj_id: <self's obj_id>, class: <self's class>, key: `#{key}`, value: <value from #{args[1]}> }.
      STEPS
    end
  end
end
