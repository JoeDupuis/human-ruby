module Opcodes
  class Jmpif < Opcode
    handles "JMPIF"
    description "Conditional jump: if R[a] is truthy (anything other than nil/false), continue at the given byte-address. Otherwise fall through."

    def render
      target = step_for_address(args[1])
      if target
        "If the value in #{args[0]} is truthy (not nil, not false), skip to step #{target}. Otherwise continue with the next step.\t{{STEP_LINK:#{target}}}"
      else
        "If the value in #{args[0]} is truthy (not nil, not false), continue executing at the instruction at address #{args[1]}. Otherwise continue with the next instruction."
      end
    end
  end
end
