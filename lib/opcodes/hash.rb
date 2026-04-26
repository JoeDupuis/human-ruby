module Opcodes
  class Hash < Opcode
    handles "HASH"
    description "Build a Hash from `b` key/value pairs starting at R[a]: R[a]=k1, R[a+1]=v1, R[a+2]=k2, R[a+3]=v2, ... The hash is stored in R[a]."

    def render
      n = args[1].to_i
      if n.zero?
        "Build an empty Hash. Put it in #{args[0]}."
      else
        last = reg_at(args[0], n * 2 - 1)
        "Build a Hash with #{n} pair(s) read from #{args[0]} through #{last} (alternating key, value). Put it in #{args[0]}."
      end
    end
  end
end
