module Opcodes
  class Err < Opcode
    handles "ERR"
    description "Raise a `LocalJumpError` (or similar) with the message string from the Pool. Used for compile-time-detected control-flow errors (a stray `break` or `next` outside a loop)."

    def render
      [set("Raise a LocalJumpError with the message from the Pool entry shown above.", "")]
    end
  end
end
