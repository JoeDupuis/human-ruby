module Opcodes
  class Loadi16 < Opcode
    handles "LOADI16"
    description "Set the target register to an inline 16-bit signed integer literal."

    def render
      [set("Set #{args[0]} to:", "#{args[1]}", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
