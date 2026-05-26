require_relative "range_alloc"

module Opcodes
  class RangeExc < Opcode
    include RangeAlloc

    handles "RANGE_EXC"
    description "Build an exclusive Range from R[a]...R[a+1] (excluding the upper bound) and put it in R[a]. The Range lives on the ObjectHeap with begin, end, and exclusive=true rows."

    def render
      render_range_alloc(inclusive: false)
    end
  end
end
