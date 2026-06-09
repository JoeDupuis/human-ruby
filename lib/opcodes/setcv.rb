module Opcodes
  class Setcv < Opcode
    handles "SETCV"
    description "Write the value in the source register into a class variable (`@@name`)."

    def render
      [set("Set the class variable #{args[0]} on `self`'s class to the value in #{args[1]}.", "")]
    end
  end
end
