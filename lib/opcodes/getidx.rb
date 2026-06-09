require_relative "range_slice"

module Opcodes
  class Getidx < Opcode
    include RangeSlice

    handles "GETIDX"
    description "Index into the value in R[a] using the index in R[a+1] (i.e. `R[a] = R[a][R[a+1]]`). Optimized form of `obj[key]` when emitted by mrbc. When the index is a Range (the preceding RANGE_INC/RANGE_EXC just built one in R[a+1]), allocate a new Array on the ObjectHeap with the sliced elements."

    def render
      dest_arg = args[0]
      idx_arg  = args[1].to_s.delete("()")
      a    = dest_arg.sub(/^R/, "").to_i
      idx  = idx_arg.sub(/^R/, "").to_i

      if previous_sets_range?(idx)
        render_slice(recv_reg: a, idx_reg: idx, dest_reg: a)
      else
        [set("Index into the value in #{dest_arg} using the value in #{idx_arg} as the key. Store the result back in #{dest_arg}.", "", link: "{{NAV_REG:#{dest_arg}}}")]
      end
    end
  end
end
