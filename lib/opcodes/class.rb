module Opcodes
  class Class < Opcode
    handles "CLASS"
    description "Define (or reopen) a class. The outer-scope module is in R[a], the class name is the symbol arg, the optional superclass is in R[a+1]. The resulting class is stored back into R[a]."

    def render
      "Define (or reopen) a class named #{args[1]} inside the module in #{args[0]}, with the value in #{reg_at(args[0], 1)} as its superclass (use Object if it's nil). Put the class in #{args[0]}."
    end
  end
end
