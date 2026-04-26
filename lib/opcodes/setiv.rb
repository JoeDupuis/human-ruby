module Opcodes
  class Setiv < Opcode
    handles "SETIV"
    description "Write the value in the source register into an instance variable on `self` (the current frame's R0). Adds the property if it doesn't already exist on the object."

    def render
      "On the Object Heap, find the row for `self` (whatever object is in R0). Set its #{args[0]} property to the value in #{args[1]} (add the property if it doesn't already exist)."
    end
  end
end
