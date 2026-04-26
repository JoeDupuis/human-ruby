module Opcodes
  class Super < Opcode
    handles "SUPER"
    description "Invoke `super` — call the same method on the superclass. Positional args sit in R[a+1]..R[a+n]. The return value goes into R[a]."

    def render
      n = args[1].to_s.sub(/^n=/, "")
      "Call the same method (the one this frame is running) on the superclass, passing #{n} positional arg(s) starting at #{reg_at(args[0], 1)}. Put the return value in #{args[0]}."
    end
  end
end
