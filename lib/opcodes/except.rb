module Opcodes
  class Except < Opcode
    handles "EXCEPT"
    description "Inside a rescue handler, copy the current pending exception into R[a]."

    def render
      "Copy the currently-raised exception into #{args[0]}.\t\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
