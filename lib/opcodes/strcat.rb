module Opcodes
  class Strcat < Opcode
    handles "STRCAT"
    description "Append the string in R[a+1] onto the string in R[a]. R[a] is mutated in place."

    def render
      src = args[1].to_s.delete("()")
      src_idx = src.sub(/^R/, "")
      dest_idx = args[0].sub(/^R/, "")
      "Copy into #{args[0]}:\t=Editable_R#{dest_idx} & Editable_R#{src_idx}"
    end
  end
end
