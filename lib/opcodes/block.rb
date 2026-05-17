module Opcodes
  class Block < Opcode
    handles "BLOCK"
    description "Create a Proc with block semantics (loose arity, `return` is a non-local return through the enclosing method) from the irep at index `b`. Captures the current frame as its closure."

    def render
      "Wrap the body in #{args[1]} as a block Proc, capturing this frame as its closure. Set #{args[0]} to that block Proc.\t\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
