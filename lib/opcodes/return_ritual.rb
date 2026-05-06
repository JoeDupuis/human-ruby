module Opcodes
  module ReturnRitual
    def return_ritual(value_phrase:, kind: :normal)
      case kind
      when :return_blk
        unwind = "Walk up CallStack to the enclosing method's frame, deleting every frame in between (including this one)."
      when :break
        unwind = "Walk up CallStack to the method that yielded into this block. Delete every frame in between (including this one)."
      else
        unwind = "Pop this frame: delete the top row of CallStack."
      end

      <<~STEPS.strip
        Return ritual:
        1. Read the return value: #{value_phrase}.
        2. On CallStack, look at the row below this one (the caller). Note its base_offset and its return_into_reg.
        3. Compute the target slot on VMStack: target_addr = caller_base_offset + return_into_reg_index × 8 — i.e. the slot at row (target_addr / 8 + 1) in VMStack.
        4. Write the return value into that VMStack.Editable cell. The CallStack resume_link in step 6 will navigate you to the right place; for the write itself, jump to VMStack first.
        5. #{unwind}
        6. Click the new top row's resume_link to jump to the caller's irep sheet at its parked step.
        7. On the caller's sheet, copy Initial → Editable to page in the caller's register state (including the return value you just wrote). Resume at parked_at_step + 1.
      STEPS
    end
  end
end
