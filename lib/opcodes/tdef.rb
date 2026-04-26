module Opcodes
  class Tdef < Opcode
    handles "TDEF"
    description "Define an instance method on the *target class* (the class currently being opened by an EXEC frame). The method body is the irep at index `c`. R[a] is replaced with the symbol of the method name."

    def render
      "Define an instance method named #{args[1]} on the target class (the class currently being opened), using the body in #{args[2]}. Put the symbol #{args[1]} in #{args[0]}."
    end
  end
end
