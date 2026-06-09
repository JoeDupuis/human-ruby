module Opcodes
  class Argary < Opcode
    handles "ARGARY"
    description "Materialize the current frame's incoming arguments as an Array (used by `super` without parens, and by some block-arg handling). The encoded byte breaks down as `m1:r:m2:d:lv` — pre-rest mandatory count, rest flag, post-rest mandatory count, has-defaults flag, lexical-var depth."

    def render
      [set("Build an Array from this frame's incoming arguments (using the layout `#{args[1]}` = m1:r:m2:d:lv). Put the array in #{args[0]}.", "", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
