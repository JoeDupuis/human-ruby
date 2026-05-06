module Opcodes
  class Getiv < Opcode
    handles "GETIV"
    description "Read an instance variable from `self` (the current frame's R0) into the target register. If the property is unset, the value is nil."

    def render
      key = args[1]
      <<~STEPS.strip
        Read instance variable #{key}:
        1. Read R0 — that's `self`'s obj_id (e.g. obj_3).
        2. On ObjectHeap, scan for the row where obj_id matches that value AND key = `#{key}`.
        3. If a matching row exists, read the `value` column (the cell_ref column shows you the exact cell coordinate).
        4. If no matching row exists, the value is nil.
        5. Write that value into #{args[0]}.
      STEPS
    end
  end
end
