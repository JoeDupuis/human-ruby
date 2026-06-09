module Opcodes
  class Setmcnst < Opcode
    handles "SETMCNST"
    description "Set a constant inside a module/class held in a register (`Mod::CONST = value`). The first arg names the destination as `(Rn)::Sym`; the value comes from the source register."

    def render
      receiver, sym = args[0].to_s.split("::", 2)
      [set("Set the constant #{sym} inside the module/class held in #{receiver.delete('()')} to the value in #{args[1]}.", "")]
    end
  end
end
