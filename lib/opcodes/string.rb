module Opcodes
  class String < Opcode
    handles "STRING"
    description "Duplicate a string literal from the Pool into the target register. The copy is mutable; later STRCATs may modify it."

    def render
      pool_idx = args[1].to_s.sub(/^L\[(\d+)\]$/, '\1').to_i
      pool_data = @context[:pool]
      if pool_data && (pool_data[pool_idx].nil? || pool_data[pool_idx] == "")
        [del("Clear #{args[0]}.", link: "{{NAV_REG:#{args[0]}}}", value: "")]
      else
        [set("Set #{args[0]} to:", "=Pool_L#{pool_idx}", link: "{{NAV_REG:#{args[0]}}}")]
      end
    end
  end
end
