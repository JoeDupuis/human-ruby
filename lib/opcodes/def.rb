module Opcodes
  class Def < Opcode
    handles "DEF"
    description "Define a method on the class in R[a], using the Proc/Lambda in R[a+1] as the body. R[a] is replaced with the symbol of the method name."

    def render
      src = args[2].to_s.delete("()")
      "Define a method named #{args[1]} on the class in #{args[0]}, using the Proc/Lambda in #{src} as the body. Put the symbol #{args[1]} in #{args[0]}."
    end
  end
end
