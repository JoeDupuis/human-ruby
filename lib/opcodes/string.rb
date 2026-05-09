module Opcodes
  class String < Opcode
    handles "STRING"
    description "Duplicate a string literal from the Pool into the target register. The copy is mutable; later STRCATs may modify it."

    def render
      pool_idx = args[1].to_s.sub(/^L\[(\d+)\]$/, '\1')
      "Copy a fresh copy of #{args[1]} into #{args[0]}:\t=Pool_L#{pool_idx}"
    end
  end
end
