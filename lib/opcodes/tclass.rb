module Opcodes
  class Tclass < Opcode
    handles "TCLASS"
    description "Read the *target class* of the current frame (the class currently being opened, used as the receiver of TDEF / ALIAS / UNDEF) into R[a]."

    def render
      "Look up the target class for this frame (the class currently being opened). Set #{args[0]} to that class.\t\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
