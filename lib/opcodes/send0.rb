require_relative "send_primitives"

module Opcodes
  class Send0 < Opcode
    include SendPrimitives

    handles "SEND0"
    description "Call a method on the value in R[a] with no arguments. The return value replaces R[a]."

    def render
      arity = [0, 0]
      receiver_phrase = "the value in #{args[0]}"
      primitive = primitive_phrase(args[1], dest: args[0], receiver_phrase: receiver_phrase, arity: arity)
      return primitive if primitive

      "Call #{args[1]} on #{receiver_phrase} with no arguments. Replace #{args[0]} with the return value."
    end
  end
end
