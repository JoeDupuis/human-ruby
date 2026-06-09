module Opcodes
  class Jmpnil < Opcode
    handles "JMPNIL"
    description "Conditional jump: if R[a] is exactly nil (false does not match), continue at the given byte-address. Used by safe-navigation `&.`."

    def render
      target = step_for_address(args[1])
      current = step_number
      if target && current
        next_step = current + 1
        reg = args[0]
        n = reg.sub(/^R/, "")
        nil_test = %{OR(ISBLANK(Editable_R#{n}), Editable_R#{n}="nil")}
        desc = %{=IF(#{nil_test}, "Skip to step #{target}", "Continue to step #{next_step}")}
        # Purple by default; {{STEP_LINK_IF}} drives the yellow-on-skip flip
        # (gated link + CF) via resolve_step_link_placeholders. See jmpif.rb.
        [step_link_if_skip(desc, "{{STEP_LINK_IF:nil:#{reg}:#{target}:#{next_step}}}")]
      else
        [skip("If the value in #{args[0]} is exactly nil (false does not count), continue executing at the instruction at address #{args[1]}. Otherwise continue with the next instruction.")]
      end
    end
  end
end
