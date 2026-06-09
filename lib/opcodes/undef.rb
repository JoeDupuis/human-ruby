module Opcodes
  class Undef < Opcode
    handles "UNDEF"
    description "Undefine a method on the target class (the class currently being opened): `undef name`."

    def render
      [set("On the target class (the class currently being opened), undefine the method #{args[0]}.", "")]
    end
  end
end
