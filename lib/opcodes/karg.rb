module Opcodes
  class Karg < Opcode
    handles "KARG"
    description "Pull a value out of the keyword-args dict by name and remove that key. Used to bind named keyword params to their local register."

    def render
      "Look up #{args[1]} in this frame's keyword-args dict. Copy its value into #{args[0]} and remove that entry from the dict."
    end
  end
end
