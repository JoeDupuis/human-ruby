module Opcodes
  class Oclass < Opcode
    handles "OCLASS"
    description "Load the `::Object` class (the root class of the class hierarchy) into R[a]."

    def render
      "Put the `::Object` class (the root of the class hierarchy) in #{args[0]}."
    end
  end
end
