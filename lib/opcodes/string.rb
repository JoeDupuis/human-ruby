module Opcodes
  class String < Opcode
    handles "STRING"
    description "Duplicate a string literal from the Pool into the target register. The copy is mutable; later STRCATs may modify it."

    def render
      "Read the string at #{args[1]} from the Pool, make a fresh copy of it, and put that copy in #{args[0]}."
    end
  end
end
