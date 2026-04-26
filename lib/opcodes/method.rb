module Opcodes
  class Method < Opcode
    handles "METHOD"
    description "Create a method-Proc from the irep at index `b` (used as the body argument to DEF). No closure capture — the method body runs with its own frame."

    def render
      "Wrap the body in #{args[1]} as a method-Proc (used as the body for an upcoming DEF). Put it in #{args[0]}."
    end
  end
end
