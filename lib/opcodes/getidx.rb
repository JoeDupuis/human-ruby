module Opcodes
  class Getidx < Opcode
    handles "GETIDX"
    description "Index into the value in R[a] using the index in R[a+1] (i.e. `R[a] = R[a][R[a+1]]`). Optimized form of `obj[key]` when emitted by mrbc."

    def render
      idx = args[1].to_s.delete("()")
      "Index into the value in #{args[0]} using the value in #{idx} as the key. Store the result back in #{args[0]}.\t\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
