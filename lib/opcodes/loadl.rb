module Opcodes
  class Loadl < Opcode
    handles "LOADL"
    description "Set the target register to a literal from the Pool. The Pool stores literals (large ints, floats, strings) too big to inline in the bytecode."

    def render
      pool_idx = args[1].to_s.sub(/^L\[(\d+)\]$/, '\1')
      [set("Set #{args[0]} to:", "=Pool_L#{pool_idx}", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
