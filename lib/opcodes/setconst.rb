module Opcodes
  class Setconst < Opcode
    handles "SETCONST"
    description "Write the value in the source register into a constant in the current lexical scope."

    def render
      [set("Set the constant `#{args[0]}` (in the current lexical scope) to the value in #{args[1]}.", "")]
    end
  end
end
