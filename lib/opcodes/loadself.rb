module Opcodes
  class Loadself < Opcode
    handles "LOADSELF"
    description "Copy R0 (the current frame's `self`) into the target register."

    def render
      "Copy the value from R0 (`self`) into #{args[0]}:\t=Editable_R0\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
