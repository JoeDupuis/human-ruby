module Opcodes
  class Getidx0 < Opcode
    handles "GETIDX0"
    description "Read element 0 from the array/object in R[b] into R[a] (`R[a] = R[b][0]`). The slot at R[a+1] is reserved for the next method call."

    def render
      src = args[1].to_s.sub(/\[0\]$/, "")
      [set("Read element 0 from the value in #{src}. Set #{args[0]} to that element. (#{reg_at(args[0], 1)} is reserved for the next method call.)", "", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
