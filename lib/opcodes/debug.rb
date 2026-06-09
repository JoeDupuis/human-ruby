module Opcodes
  class Debug < Opcode
    handles "DEBUG"
    description "Internal debugging hook (called from `mrb_debug_hook`). The three operands are passed to the hook handler. Unused in normal execution."

    def render
      [set("Call the VM's debugging hook with operands #{args[0]}, #{args[1]}, #{args[2]}. (No-op when no debugger is attached.)", "")]
    end
  end
end
