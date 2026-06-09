module Opcodes
  class Aref < Opcode
    handles "AREF"
    description "Read element at literal index `c` from the array in R[b], placing the result in R[a]. Used by destructuring assignment (`a, b = arr`). Out-of-bounds reads return nil."

    def render
      [set("Read element at index #{args[2]} from the Array in #{args[1]} (or nil if out of bounds). Set #{args[0]} to that element.", "", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
