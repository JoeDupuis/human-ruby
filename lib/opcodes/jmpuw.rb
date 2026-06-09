require_relative "jump_ritual"

module Opcodes
  class Jmpuw < Opcode
    include JumpRitual

    handles "JMPUW"
    description "Unwind-and-jump: like JMP but also runs any pending ensure-handlers between the current point and the target address."

    def render
      target = step_for_address(args[0])
      body = jump_body(target, suffix: "First run any ensure-handlers between here and there.")
      return body if body

      [skip("Continue executing at the instruction at address #{args[0]}, but first run any ensure-handlers between here and there.")]
    end
  end
end
