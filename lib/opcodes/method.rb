module Opcodes
  class Method < Opcode
    handles "METHOD"
    description "Create a method-Proc from the irep at index `b` (used as the body argument to DEF). No closure capture — the method body runs with its own frame."

    def render
      [set("Look up #{args[1]} in this irep's CHILD IREPS table — that gives you the callee's irep name. Set #{args[0]} to a method-Proc marker carrying that irep name (an upcoming DEF will read it back).", "", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
