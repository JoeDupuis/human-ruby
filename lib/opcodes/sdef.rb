module Opcodes
  class Sdef < Opcode
    handles "SDEF"
    description "Define a singleton method on the object in R[a] (i.e. `def obj.name`). The method body is the irep at index `c`. R[a] is replaced with the symbol of the method name."

    def render
      "Define a singleton method named #{args[1]} on the object in #{args[0]}, using the body in #{args[2]}. Put the symbol #{args[1]} in #{args[0]}."
    end
  end
end
