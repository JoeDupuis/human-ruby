module Opcodes
  class Strcat < Opcode
    handles "STRCAT"
    description "Append the string in R[a+1] onto the string in R[a]. R[a] is mutated in place."

    def render
      src = args[1].to_s.delete("()")
      src_idx = src.sub(/^R/, "")
      dest_idx = args[0].sub(/^R/, "")
      # Ruby string interpolation calls .to_s on the source. For symbols
      # that means dropping the leading colon (`:foo` → `"foo"`).
      src_expr = "IF(LEFT(Editable_R#{src_idx}, 1)=\":\", MID(Editable_R#{src_idx}, 2, 1000), Editable_R#{src_idx})"
      [set("Set #{args[0]} to:", "=Editable_R#{dest_idx} & #{src_expr}", link: "{{NAV_REG:#{args[0]}}}")]
    end
  end
end
