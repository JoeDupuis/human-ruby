module Opcodes
  class Rescue < Opcode
    handles "RESCUE"
    description "Test whether the exception in R[a] is an instance of the class in R[b]. Replace R[b] with true or false. Used to dispatch between rescue clauses."

    def render
      [set("Check whether the exception in #{args[0]} is an instance of the class in #{args[1]}. Replace #{args[1]} with true or false.", "")]
    end
  end
end
