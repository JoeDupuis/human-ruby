module Opcodes
  class KeyP < Opcode
    handles "KEY_P"
    description "Test whether the keyword-args dict in the current frame contains a given key. Stores true/false in R[a]."

    def render
      "Check whether the keyword-args dict for this frame contains the key #{args[1]}. Set #{args[0]} to true or false accordingly."
    end
  end
end
