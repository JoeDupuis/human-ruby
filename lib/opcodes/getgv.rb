module Opcodes
  class Getgv < Opcode
    handles "GETGV"
    description "Read a global variable into the target register. Globals live outside the frame, in a process-wide table."

    def render
      "Read the global variable #{args[1]}. Copy its value into #{args[0]}.\t\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
