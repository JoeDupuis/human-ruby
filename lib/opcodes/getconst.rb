module Opcodes
  class Getconst < Opcode
    handles "GETCONST"
    description "Read a constant by name (using normal Ruby constant lookup) into the target register."

    def render
      "Look up the constant `#{args[1]}` (normal Ruby constant lookup, walking lexical and ancestor scopes). Copy its value into #{args[0]}."
    end
  end
end
