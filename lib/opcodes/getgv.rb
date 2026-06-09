module Opcodes
  class Getgv < Opcode
    handles "GETGV"
    description "Read a global variable into the target register. Globals live outside the frame, in a process-wide table."

    def render
      [set("Read the global variable #{args[1]}. Set #{args[0]} to its value.", "", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
