module Opcodes
  class Getcv < Opcode
    handles "GETCV"
    description "Read a class variable (`@@name`) into the target register. The class variable lives on `self`'s class (or its ancestor chain)."

    def render
      "Look up the class variable #{args[1]} on `self`'s class (walk up the ancestor chain if needed). Copy its value into #{args[0]}.\t\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
