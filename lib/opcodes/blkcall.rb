require_relative "send_ritual"

module Opcodes
  class Blkcall < Opcode
    include SendRitual

    handles "BLKCALL"
    description "Direct block call: invoke the Proc/block held in R[a], passing R[a+1]..R[a+b] as args. Pushes a frame into the Proc's own irep (looked up on the ObjectHeap). The return value replaces R[a]. (Simplification: the new frame's R0 aliases R[a]; we do not separately re-seed it from the Proc's captured `self`, which only matters for blocks that read `self`/ivars.)"

    def render
      dest = args[0]
      b = args[1].to_i
      arity = [b, 0]
      first = reg_at(dest, 1)
      summary =
        case b
        when 0 then "no args"
        when 1 then "1 arg in #{first}"
        else "#{b} args in #{first}..#{reg_at(dest, b)}"
        end
      send_ritual(
        receiver_kind: :block,
        dest: dest,
        method_sym: ":call",
        arg_phrase: { arity: arity, summary: summary }
      )
    end
  end
end
