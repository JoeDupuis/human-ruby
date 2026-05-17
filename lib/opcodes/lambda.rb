module Opcodes
  class Lambda < Opcode
    handles "LAMBDA"
    description "Create a Proc with lambda semantics (strict arity, `return` returns from the lambda) from the irep at index `b`. Captures the current frame's locals as its closure."

    def render
      "Wrap the body in #{args[1]} as a lambda Proc, capturing this frame as its closure (so it can read/write the locals here). Set #{args[0]} to that lambda Proc.\t\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
