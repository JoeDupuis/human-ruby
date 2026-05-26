require_relative "range_alloc"

module Opcodes
  class RangeInc < Opcode
    include RangeAlloc

    handles "RANGE_INC"
    description "Build an inclusive Range from R[a]..R[a+1] and put it in R[a]. The Range lives on the ObjectHeap: one `begin` row, one `end` row, and an `exclusive` flag set to `false`."

    def render
      render_range_alloc(inclusive: true)
    end
  end
end
