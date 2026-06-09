module Opcodes
  class Matcherr < Opcode
    handles "MATCHERR"
    description "If the value in R[a] is falsy, raise `NoMatchingPatternError`. Used at the end of `case/in` pattern matching when no `else` clause matched."

    def render
      [skip("If the value in #{args[0]} is falsy (nil or false), raise NoMatchingPatternError. Otherwise do nothing.")]
    end
  end
end
