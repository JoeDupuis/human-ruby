module Opcodes
  class Setidx < Opcode
    handles "SETIDX"
    description "Assign into a collection: `R[a][R[a+1]] = R[a+2]`. Optimized form of `obj[key] = value`."

    def render
      idx = args[1].to_s.delete("()")
      val = args[2].to_s.delete("()")
      [set("Index into the value in #{args[0]} using the value in #{idx} as the key. Set that slot to the value in #{val}.", "")]
    end
  end
end
