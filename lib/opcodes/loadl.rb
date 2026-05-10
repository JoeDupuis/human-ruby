module Opcodes
  class Loadl < Opcode
    handles "LOADL"
    description "Copy a literal from the Pool into the target register. The Pool stores literals (large ints, floats, strings) too big to inline in the bytecode."

    def render
      pool_idx = args[1].to_s.sub(/^L\[(\d+)\]$/, '\1')
      "Copy #{args[1]} into #{args[0]}:\t=Pool_L#{pool_idx}\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
