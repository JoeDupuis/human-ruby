require_relative "send_primitives"

module Opcodes
  class Ssend0 < Opcode
    include SendPrimitives

    handles "SSEND0"
    description "Call a method on `self` (R0) with no arguments. The return value goes into R[a]."

    def render
      arity = [0, 0]
      receiver_phrase = "`self` (R0)"
      primitive = primitive_phrase(args[1], dest: args[0], receiver_phrase: receiver_phrase, arity: arity)
      return primitive if primitive

      "Call #{args[1]} on #{receiver_phrase} with no arguments. Put the return value in #{args[0]}."
    end
  end
end
