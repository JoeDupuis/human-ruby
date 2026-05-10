module Opcodes
  class Getmcnst < Opcode
    handles "GETMCNST"
    description "Look up a constant scoped to a module/class held in a register (`Mod::CONST`). The receiver register is shown in the second arg as `(Rn)::Sym`."

    def render
      receiver, sym = args[1].to_s.split("::", 2)
      "Look up the constant #{sym} inside the module/class held in #{receiver.delete('()')}. Copy its value into #{args[0]}.\t\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
