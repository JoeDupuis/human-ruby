module Opcodes
  class Blkpush < Opcode
    handles "BLKPUSH"
    description "Read the current frame's incoming block argument (the `&block` slot) into R[a]. The encoded byte breaks down as `m1:r:m2:d:lv` and tells the VM where in the locals layout to find the block."

    def render
      "Read this frame's incoming block (the `&block`-style argument, located via the layout `#{args[1]}` = m1:r:m2:d:lv). Set #{args[0]} to that block.\t\t{{NAV_REG:#{args[0]}}}"
    end
  end
end
