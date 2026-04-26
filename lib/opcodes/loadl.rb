module Opcodes
  class Loadl < Opcode
    handles "LOADL"
    description "Copy a literal from the Pool into the target register. The Pool stores literals (large ints, floats, strings) too big to inline in the bytecode."

    def render
      "Read the value at #{args[1]} from the Pool. Copy it into #{args[0]}."
    end
  end
end
