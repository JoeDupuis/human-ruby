module Opcodes
  class Getsv < Opcode
    handles "GETSV"
    description "Read a special variable (such as `$1`, `$~`) into the target register."

    def render
      "Read the special variable #{args[1]}. Copy its value into #{args[0]}.\t\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
