module Opcodes
  class Jmpif < Opcode
    handles "JMPIF"
    description "Conditional jump: if R[a] is truthy (anything other than nil/false), continue at the given byte-address. Otherwise fall through."

    def render
      target = step_for_address(args[1])
      current = step_number
      if target && current
        next_step = current + 1
        reg = args[0]
        n = reg.sub(/^R/, "")
        falsy = %{OR(ISBLANK(Editable_R#{n}), Editable_R#{n}=FALSE, Editable_R#{n}="false", Editable_R#{n}="nil")}
        desc = %{=IF(#{falsy}, "Continue to step #{next_step}", "Skip to step #{target}")}
        "#{desc}\t{{STEP_LINK_IF:truthy:#{reg}:#{target}:#{next_step}}}"
      else
        "If the value in #{args[0]} is truthy (not nil, not false), continue executing at the instruction at address #{args[1]}. Otherwise continue with the next instruction."
      end
    end
  end
end
