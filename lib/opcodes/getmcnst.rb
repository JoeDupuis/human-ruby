module Opcodes
  class Getmcnst < Opcode
    handles "GETMCNST"
    description "Look up a constant scoped to a module/class held in a register (`Mod::CONST`). The receiver register is shown in the second arg as `(Rn)::Sym`."

    def render
      receiver, sym = args[1].to_s.split("::", 2)
      [set("Look up the constant #{sym} inside the module/class held in #{receiver.delete('()')}. Set #{args[0]} to its value.", "", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
