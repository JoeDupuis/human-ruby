require_relative "jump_ritual"

module Opcodes
  class Jmp < Opcode
    include JumpRitual

    handles "JMP"
    description "Unconditional jump: continue execution at the given byte-address within this frame's bytecode."

    def render
      target = step_for_address(args[0])
      body = jump_body(target)
      return body if body

      [skip("Continue executing at the instruction at address #{args[0]}.")]
    end
  end
end
