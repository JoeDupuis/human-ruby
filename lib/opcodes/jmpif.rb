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
        # Purple by default (single-step "Continue"); the {{STEP_LINK_IF}} token
        # in the link column is resolved by resolve_step_link_placeholders, which
        # also adds the CF that flips the row/link yellow exactly when the
        # multi-step "Skip to step N" branch fires. So no hand-declared flip here.
        [step_link_if_skip(desc, "{{STEP_LINK_IF:truthy:#{reg}:#{target}:#{next_step}}}")]
      else
        [skip("If the value in #{args[0]} is truthy (not nil, not false), continue executing at the instruction at address #{args[1]}. Otherwise continue with the next instruction.")]
      end
    end
  end
end
