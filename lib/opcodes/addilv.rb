module Opcodes
  class Addilv < Opcode
    handles "ADDILV"
    description "Add an inline integer literal to the value in R[a], storing the sum back in R[a]. R[b] and R[b+1] are reserved as working space for the immediately following method-call sequence; you do not need to touch them here."

    def render
      "Add #{args[2]} to the value in #{args[0]}. Store the sum in #{args[0]}. (#{args[1]} is reserved for the next method call.)"
    end
  end
end
