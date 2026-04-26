module Opcodes
  class Getiv < Opcode
    handles "GETIV"
    description "Read an instance variable from `self` (the current frame's R0) into the target register. If the property is unset, the value is nil."

    def render
      "On the Object Heap, find the row for `self` (whatever object is in R0). Read its #{args[1]} property. Copy that value into #{args[0]} (use nil if the property is unset)."
    end
  end
end
