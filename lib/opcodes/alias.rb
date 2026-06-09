module Opcodes
  class Alias < Opcode
    handles "ALIAS"
    description "Alias one method name to another on the target class (the class currently being opened): `alias new old`."

    def render
      old = args[1].to_s
      old = ":#{old}" unless old.start_with?(":")
      [set("On the target class (the class currently being opened), make #{args[0]} an alias for #{old}.", "")]
    end
  end
end
