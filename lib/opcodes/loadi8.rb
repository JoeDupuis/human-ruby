module Opcodes
  class Loadi8 < Opcode
    handles "LOADI8"
    description "Set the target register to an inline 8-bit integer literal (0..255)."

    def render
      [set("Set #{args[0]} to:", "#{args[1]}", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
