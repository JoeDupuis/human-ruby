module Opcodes
  class Arysplat < Opcode
    handles "ARYSPLAT"
    description "Coerce the value in R[a] into an Array (the equivalent of `*x` splat coercion). Non-arrays become a one-element array; nil becomes the empty array."

    def render
      [set("Coerce the value in #{args[0]} into an Array, in place: nil becomes [], a non-Array becomes a one-element wrapper, an Array stays as-is.", "")]
    end
  end
end
