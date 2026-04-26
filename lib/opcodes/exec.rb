module Opcodes
  class Exec < Opcode
    handles "EXEC"
    description "Execute the body of a class/module definition: enter the irep at index `b` with `self` set to R[a] (the class/module just opened by CLASS/MODULE). The frame's return value goes back into R[a]."

    def render
      "Run the class/module body in #{args[1]} as a fresh frame, with `self` set to the class in #{args[0]}. When that frame returns, put its return value back in #{args[0]}."
    end
  end
end
