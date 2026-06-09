module Opcodes
  class Jmpnot < Opcode
    handles "JMPNOT"
    description "Conditional jump: if R[a] is falsy (nil or false), continue at the given byte-address. Otherwise fall through."

    def render
      target = step_for_address(args[1])
      current = step_number
      if target && current
        next_step = current + 1
        reg = args[0]
        n = reg.sub(/^R/, "")
        falsy = %{OR(ISBLANK(Editable_R#{n}), Editable_R#{n}=FALSE, Editable_R#{n}="false", Editable_R#{n}="nil")}
        desc = %{=IF(#{falsy}, "Skip to step #{target}", "Continue to step #{next_step}")}
        # Purple by default; {{STEP_LINK_IF}} drives the yellow-on-skip flip
        # (gated link + CF) via resolve_step_link_placeholders. See jmpif.rb.
        [step_link_if_skip(desc, "{{STEP_LINK_IF:falsy:#{reg}:#{target}:#{next_step}}}")]
      else
        [skip("If the value in #{args[0]} is falsy (nil or false), continue executing at the instruction at address #{args[1]}. Otherwise continue with the next instruction.")]
      end
    end
  end
end
