module Opcodes
  class Sclass < Opcode
    handles "SCLASS"
    description "Replace R[a] with the singleton class of the value currently there. Used by `class << obj` and to add singleton methods."

    def render
      "Replace #{args[0]} with the singleton class of whatever object is currently in #{args[0]}."
    end
  end
end
