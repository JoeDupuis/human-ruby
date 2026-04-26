module Opcodes
  class Strcat < Opcode
    handles "STRCAT"
    description "Append the string in R[a+1] onto the string in R[a]. R[a] is mutated in place."

    def render
      src = args[1].to_s.delete("()")
      "Append the value in #{src} to the string in #{args[0]} (modifying #{args[0]} in place)."
    end
  end
end
