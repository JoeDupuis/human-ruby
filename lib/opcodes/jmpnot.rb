module Opcodes
  class Jmpnot < Opcode
    handles "JMPNOT"
    description "Conditional jump: if R[a] is falsy (nil or false), continue at the given byte-address. Otherwise fall through."

    def render
      target = step_for_address(args[1])
      if target
        "If the value in #{args[0]} is falsy (nil or false), skip to step #{target}. Otherwise continue with the next step.\t{{STEP_LINK:#{target}}}"
      else
        "If the value in #{args[0]} is falsy (nil or false), continue executing at the instruction at address #{args[1]}. Otherwise continue with the next instruction."
      end
    end
  end
end
