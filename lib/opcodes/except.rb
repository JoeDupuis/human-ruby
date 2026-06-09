module Opcodes
  class Except < Opcode
    handles "EXCEPT"
    description "Inside a rescue handler, set R[a] to the current pending exception."

    def render
      [set("Set #{args[0]} to the currently-raised exception.", "", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
