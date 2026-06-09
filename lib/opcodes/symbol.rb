module Opcodes
  class Symbol < Opcode
    handles "SYMBOL"
    description "Read a string literal from the Pool, intern it as a symbol, and store that symbol in the target register."

    def render
      [set("Read the string at #{args[1]} from the Pool. Set #{args[0]} to the symbol with that name.", "", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
