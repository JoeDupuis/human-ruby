module Opcodes
  class Stop < Opcode
    handles "STOP"
    description "Halt the VM. Always the last instruction in the top-level (main) frame."

    def render
      [skip("The program is finished. Stop executing.")]
    end
  end
end
