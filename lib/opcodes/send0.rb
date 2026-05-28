require_relative "send_primitives"
require_relative "send_ritual"

module Opcodes
  class Send0 < Opcode
    include SendPrimitives
    include SendRitual

    handles "SEND0"
    description "Call a method on the value in R[a] with no arguments. The return value replaces R[a]."

    def render
      arity = [0, 0]
      receiver_phrase = "the value in #{args[0]}"
      primitive = primitive_phrase(
        args[1],
        dest: args[0],
        receiver_phrase: receiver_phrase,
        arity: arity,
        receiver_reg: args[0],
        receiver_class: const_class_for_receiver(args[0])
      )
      return primitive if primitive

      method_sym = args[1]
      if method_sym.to_s == ":new"
        return class_new_ritual(dest: args[0], arity: arity)
      end

      send_ritual(
        receiver_kind: :explicit,
        dest: args[0],
        method_sym: method_sym,
        arg_phrase: { arity: arity, summary: "no positional args" }
      )
    end
  end
end
