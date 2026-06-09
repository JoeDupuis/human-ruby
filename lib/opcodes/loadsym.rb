module Opcodes
  class Loadsym < Opcode
    handles "LOADSYM"
    description "Set the target register to a symbol from the frame's symbol table."

    def render
      [set("Set #{args[0]} to:", "#{args[1]}", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
