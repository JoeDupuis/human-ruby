module Opcodes
  class Getupvar < Opcode
    handles "GETUPVAR"
    description "Read an upvar — a local from an enclosing scope, captured via a Proc's env on ObjectHeap. `b` is the slot index in the captured frame's locals; `c` is how many lexical frames up to walk (0 = the Proc's own env)."

    def render
      dest = args[0]
      slot = args[1].to_i
      depth = args[2].to_i

      active_proc = %{INDEX(CallStack_proc_id, MATCH(MAX(CallStack_frame_id), CallStack_frame_id, 0))}
      target_proc = active_proc
      depth.times do
        target_proc = %{INDEX(ObjectHeap_value, MATCH(#{target_proc} & "|upper", ObjectHeap_lookup_key, 0))}
      end
      closure_fid = %{INDEX(ObjectHeap_value, MATCH(#{target_proc} & "|closure_frame_id", ObjectHeap_lookup_key, 0))}
      env_id_expr = %{"env_" & #{closure_fid}}
      env_value = %{INDEX(ObjectHeap_value, MATCH(#{env_id_expr} & "|slot_#{slot}", ObjectHeap_lookup_key, 0))}

      # On-stack fallback: if no env row exists yet for the captured
      # frame_id (i.e. the parent frame is still live on CallStack — the
      # common case for `each`/`times` blocks running inside a method),
      # read R[slot] from VMStack at that frame's base + slot*8.
      base_of_frame = %{INDEX(CallStack_base, MATCH(#{closure_fid}, CallStack_frame_id, 0))}
      live_value = %{INDEX(VMStack_editable, (#{base_of_frame} + #{slot}*8) / 8 + 1)}

      value_expr = %{IFERROR(#{env_value}, #{live_value})}

      [set("Set #{dest} to:", "=#{value_expr}", link: "{{NAV_REG:#{dest}}}")]
    end
  end
end
