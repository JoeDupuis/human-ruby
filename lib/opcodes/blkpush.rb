module Opcodes
  class Blkpush < Opcode
    handles "BLKPUSH"
    description "Read the current frame's incoming block argument (the `&block` slot) into R[a]. The encoded byte breaks down as `m1:r:m2:kd` plus a closure level `lv`; the VM reads `R[1 + m1+r+m2+kd]` of the frame at that level."

    def render
      dest = args[0]
      parts = args[1].to_s.split(":").map(&:to_i)
      offset = parts.sum
      lv = (@inst[:comment].to_s[/-?\d+/] || "0").to_i

      if lv.zero?
        src = "R#{1 + offset}"
        [set("Set #{dest} to (this frame's block argument, #{src}):", "=Editable_R#{1 + offset}", link: "{{NAV_REG:#{dest}}}")]
      else
        [set("Set #{dest} to the block argument of the frame #{lv} closure level(s) out (the `&block`-style slot, located via the layout #{args[1]}).", "", link: "{{NAV_REG:#{dest}}}")]
      end
    end
  end
end
