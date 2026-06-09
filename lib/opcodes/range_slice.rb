require_relative "send_ritual"

module Opcodes
  # Shared dispatcher for `array[range]` slicing.
  #
  # GETIDX and SEND :[] (with a Range arg) both route here. We resolve
  # `start` and `len` from the Range obj's begin / end / exclusive heap
  # rows via inline formula, write them into the arg registers, and
  # then run the normal SEND ritual for `Array#__slice` — the real
  # Ruby method in `lib/core_methods.rb` that walks an honest loop and
  # pushes each element with heap-aware `<<`. Scales to any slice
  # length; no static cap.
  #
  # Step order matters: `len` is written first (reads R[idx_reg],
  # which still holds the Range obj_id), then `start` (reads the same
  # register, then overwrites it). Reversing the two steps would lose
  # the Range reference before `len` could compute against it.
  module RangeSlice
    include SendRitual

    def render_slice(recv_reg:, idx_reg:, dest_reg:)
      step = step_number

      if step.nil?
        return [set("Slice the Array in R#{recv_reg} using the Range in R#{idx_reg}. Set R#{dest_reg} to the new sliced Array.", "", link: "{{NAV_REG:R#{dest_reg}}}")]
      end

      len_reg = idx_reg + 1
      recv_id   = "Editable_R#{recv_reg}"
      rng_id    = "Editable_R#{idx_reg}"
      recv_len  = %{IFERROR(INDEX(ObjectHeap_value, MATCH(#{recv_id} & "|length", ObjectHeap_lookup_key, 0)), 0)}
      rng_begin = %{INDEX(ObjectHeap_value, MATCH(#{rng_id} & "|begin", ObjectHeap_lookup_key, 0))}
      rng_end   = %{INDEX(ObjectHeap_value, MATCH(#{rng_id} & "|end", ObjectHeap_lookup_key, 0))}
      rng_exc   = %{INDEX(ObjectHeap_value, MATCH(#{rng_id} & "|exclusive", ObjectHeap_lookup_key, 0))}

      start_expr  = %{IF(#{rng_begin}="nil",0,IF(#{rng_begin}<0,#{recv_len}+#{rng_begin},#{rng_begin}))}
      finish_expr = %{IF(#{rng_end}="nil",#{recv_len}-1,IF(#{rng_end}<0,#{recv_len}+#{rng_end},#{rng_end}))}
      len_expr    = %{MAX(0,IF(#{rng_end}="nil",#{finish_expr}-(#{start_expr})+1,IF(#{rng_exc}=1,#{finish_expr}-(#{start_expr}),#{finish_expr}-(#{start_expr})+1)))}

      lines = []
      lines << set("1. Set R#{len_reg} to (slice length, computed from the Range in R#{idx_reg}):", "=#{len_expr}", link: "{{NAV_REG:R#{len_reg}}}")
      lines << set("2. Set R#{idx_reg} to (slice start — this overwrites the Range obj_id; do step 1 first):", "=#{start_expr}", link: "{{NAV_REG:R#{idx_reg}}}")

      ritual = send_ritual_body(
        receiver_kind: :explicit,
        dest: "R#{dest_reg}",
        method_sym: ":__slice",
        arg_phrase: { arity: [2, 0], summary: "(start, len)" },
        start_step: 3
      )

      lines + ritual
    end

    def previous_sets_range?(idx_reg)
      prev = previous_instruction
      return false unless prev
      return false unless %w[RANGE_INC RANGE_EXC].include?(prev[:op])
      prev_dest = prev[:args] && prev[:args][0]
      return false unless prev_dest
      prev_dest.to_s.delete("()") == "R#{idx_reg}"
    end
  end
end
