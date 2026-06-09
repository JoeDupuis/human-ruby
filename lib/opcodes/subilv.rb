module Opcodes
  class Subilv < Opcode
    handles "SUBILV"
    description "Subtract an inline integer literal from the value in R[a], storing the difference back in R[a]. R[b] and R[b+1] are reserved as working space for the immediately following method-call sequence."

    def render
      [set("Subtract #{args[2]} from the value in #{args[0]}. Set #{args[0]} to the difference. (#{args[1]} is reserved for the next method call.)", "")]
    end
  end
end
