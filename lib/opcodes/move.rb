module Opcodes
  class Move < Opcode
    handles "MOVE"
    description "Copy the value from the source register into the target register. Both registers retain their values."

    def render
      "Copy the value from #{args[1]} into #{args[0]}."
    end
  end
end
