module Opcodes
  class Setupvar < Opcode
    handles "SETUPVAR"
    description "Write to an upvar — a local in an enclosing scope, captured via a Proc's env on ObjectHeap. `b` is the slot index in the captured frame's locals; `c` is how many lexical frames up to walk (0 = the Proc's own env)."

    def render
      src = args[0]
      src_n = src.sub(/^R/, "")
      slot = args[1].to_i
      depth = args[2].to_i

      active_proc = %{INDEX(CallStack_proc_id, MATCH(MAX(CallStack_frame_id), CallStack_frame_id, 0))}
      target_proc = active_proc
      depth.times do
        target_proc = %{INDEX(ObjectHeap_value, MATCH(#{target_proc} & "|upper", ObjectHeap_lookup_key, 0))}
      end
      closure_fid = %{INDEX(ObjectHeap_value, MATCH(#{target_proc} & "|closure_frame_id", ObjectHeap_lookup_key, 0))}
      env_id_expr = %{"env_" & #{closure_fid}}
      env_slot_key = %{#{env_id_expr} & "|slot_#{slot}"}
      env_row = %{MATCH(#{env_slot_key}, ObjectHeap_lookup_key, 0) + ObjectHeap_first_data_row - 1}
      env_link = %{HYPERLINK("#'ObjectHeap'!" & ADDRESS(#{env_row}, 3, 4, TRUE), "→ env_" & #{closure_fid} & " slot_#{slot} (on heap)")}

      # On-stack fallback target: VMStack row for the captured frame's
      # R[slot]. Used when the env doesn't exist yet (parent still live).
      base_of_frame = %{INDEX(CallStack_base, MATCH(#{closure_fid}, CallStack_frame_id, 0))}
      vm_row = %{(#{base_of_frame} + #{slot}*8) / 8 + 1 + VMStack_first_data_row - 1}
      vm_link = %{HYPERLINK("#'VMStack'!" & ADDRESS(#{vm_row}, 3, 4, TRUE), "→ frame_" & #{closure_fid} & ".R#{slot} (live)")}

      link = %{=IFERROR(#{env_link}, #{vm_link})}

      [set("Write the value in #{src} into the upvar slot (paste as value if you used a formula in #{src}):", "=Editable_R#{src_n}", link: link)]
    end
  end
end
