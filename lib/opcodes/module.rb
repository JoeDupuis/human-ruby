module Opcodes
  class Module < Opcode
    handles "MODULE"
    description "Define (or reopen) a module. The outer-scope module is in R[a], the module name is the symbol arg. The resulting module is stored back into R[a]."

    def render
      "Define (or reopen) a module named #{args[1]} inside the module in #{args[0]}. Put the module in #{args[0]}."
    end
  end
end
