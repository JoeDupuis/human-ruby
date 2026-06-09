module Opcodes
  class Arycat < Opcode
    handles "ARYCAT"
    description "Concatenate the array in R[a+1] onto the array in R[a], in place."

    def render
      src = args[1].to_s.delete("()")
      [set("Append every element of the Array in #{src} to the Array in #{args[0]} (modifying #{args[0]} in place).", "")]
    end
  end
end
