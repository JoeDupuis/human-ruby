module Opcodes
  class Hash < Opcode
    handles "HASH"
    description "Build a Hash from `b` key/value pairs starting at R[a]: R[a]=k1, R[a+1]=v1, R[a+2]=k2, R[a+3]=v2, ... The hash is stored in R[a]."

    def render
      n = args[1].to_i
      dest = args[0]
      a = dest.sub(/^R/, "").to_i
      step = step_number

      if step.nil?
        return "Build an empty Hash. Put it in #{dest}." if n.zero?
        last = reg_at(dest, n * 2 - 1)
        return "Build a Hash with #{n} pair(s) read from #{dest} through #{last} (alternating key, value). Put it in #{dest}."
      end

      obj_id = %{="hash_" & MAX(CallStack_frame_id) & "_" & #{step}}

      if n.zero?
        return "Set #{dest} to:\t#{obj_id}"
      end

      last_reg = a + 2 * n - 1
      lines = []
      n.times do |i|
        key_reg = a + 2 * i
        val_reg = a + 2 * i + 1
        row_label = i.zero? ? "On ObjectHeap, in the first empty row" : "Next empty row"
        lines << "#{row_label}, column A (obj_id), type:\t#{obj_id}"
        lines << "Same row, column B (key), type:\t=Editable_R#{key_reg}"
        lines << "Same row, column C (value), type:\t=Editable_R#{val_reg}"
      end
      ((a + 1)..last_reg).each do |reg|
        lines << "Clear R#{reg}."
      end
      lines << "Set #{dest} to:\t#{obj_id}"
      lines.join("\n")
    end
  end
end
