module Opcodes
  class Exec < Opcode
    handles "EXEC"
    description "Execute the body of a class/module definition: enter the irep at index `b` with `self` set to R[a] (the class/module just opened by CLASS/MODULE). The frame's return value goes back into R[a]."

    def render
      next_step = step_number ? step_number + 1 : "(this step + 1)"
      <<~STEPS.strip
        Open the class/module body in #{args[1]} as a fresh frame:
        1. Park yourself: on CallStack, set parked_at_step = #{next_step} and return_into_reg = #{args[0]} on this frame's row.
        2. Sync VMStack (Returning → Editable, full column).
        3. Compute new_base = (this frame's base_offset) + #{args[0].sub(/^R/, "")} × 8.
        4. Look up #{args[1]} in this irep's CHILD IREPS table — that's the callee irep name.
        5. Push a CallStack row with the next free frame_id, irep = <that name>, base_offset = new_base, parked_at_step = (empty), return_into_reg = #{args[0]}. Set R0 of the new frame to the class's obj_id (read from #{args[0]}).
        6. Click resume_link to navigate. Copy Initial → Editable on the callee sheet, then run from step 1.
      STEPS
    end
  end
end
