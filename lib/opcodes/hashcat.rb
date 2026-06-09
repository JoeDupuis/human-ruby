module Opcodes
  class Hashcat < Opcode
    handles "HASHCAT"
    description "Merge the Hash in R[a+1] into the Hash in R[a], in place. Equivalent to `R[a].merge!(R[a+1])`."

    def render
      src = args[1].to_s.delete("()")
      [set("Merge every entry of the Hash in #{src} into the Hash in #{args[0]} (later keys overwrite earlier ones).", "")]
    end
  end
end
