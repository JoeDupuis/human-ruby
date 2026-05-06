require_relative "send_ritual"

module Opcodes
  class Super < Opcode
    include SendRitual

    handles "SUPER"
    description "Invoke `super` — call the same method on the superclass. Positional args sit in R[a+1]..R[a+n]. The return value goes into R[a]."

    def render
      n_str = args[1].to_s.sub(/^n=/, "")
      n = n_str == "*" ? :splat : n_str.to_i
      first = reg_at(args[0], 1)
      summary =
        case n
        when :splat then "a splatted args array in #{first}"
        when 0 then "no args"
        when 1 then "1 arg in #{first}"
        else "#{n} args in #{first}..#{reg_at(args[0], n)}"
        end
      send_ritual(
        receiver_kind: :super,
        dest: args[0],
        method_sym: "the current method",
        arg_phrase: { arity: [n, 0], summary: summary }
      )
    end
  end
end
