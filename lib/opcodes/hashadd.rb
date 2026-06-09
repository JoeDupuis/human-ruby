module Opcodes
  class Hashadd < Opcode
    handles "HASHADD"
    description "Append `b` key/value pairs starting at R[a+1] onto the Hash in R[a], in place."

    def render
      n = args[1].to_i
      first = reg_at(args[0], 1)
      last = reg_at(args[0], n * 2)
      range = n == 1 ? "#{first} and #{last}" : "#{first} through #{last}"
      [set("Add #{n} pair(s) (alternating key, value) read from #{range} into the Hash in #{args[0]}.", "")]
    end
  end
end
