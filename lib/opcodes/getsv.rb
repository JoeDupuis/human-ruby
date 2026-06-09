module Opcodes
  class Getsv < Opcode
    handles "GETSV"
    description "Read a special variable (such as `$1`, `$~`) into the target register."

    def render
      [set("Read the special variable #{args[1]}. Set #{args[0]} to its value.", "", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
