module Opcodes
  class Intern < Opcode
    handles "INTERN"
    description "Convert the string in the target register into a symbol, in place."

    def render
      [set("Take the string in #{args[0]} and replace it with the symbol of the same name.", "")]
    end
  end
end
