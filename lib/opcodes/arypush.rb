module Opcodes
  class Arypush < Opcode
    handles "ARYPUSH"
    description "Push N values from R[a+1]..R[a+N] onto the array in R[a], in place."

    def render
      n = args[1].to_i
      first = reg_at(args[0], 1)
      last = reg_at(args[0], n)
      range = n == 1 ? first : "#{first} through #{last}"
      [set("Push the values in #{range} (#{n} element#{n == 1 ? "" : "s"}) onto the end of the Array in #{args[0]}.", "")]
    end
  end
end
