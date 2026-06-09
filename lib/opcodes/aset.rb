module Opcodes
  class Aset < Opcode
    handles "ASET"
    description "Write the value in R[a] into the array in R[b] at literal index `c`."

    def render
      [set("Set element #{args[2]} of the Array in #{args[1]} to the value in #{args[0]}.", "")]
    end
  end
end
