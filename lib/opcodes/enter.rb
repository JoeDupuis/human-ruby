module Opcodes
  class Enter < Opcode
    handles "ENTER"
    description "Frame entry: validate and place incoming arguments into the local-variable registers according to the method's argument signature. The 8-tuple `n:m:o:r:m2:k:d:b` encodes: required-before, post-required, optional, has-rest, post-required-after-rest, keyword count, has-keyword-rest, has-block."

    def render
      "Validate this frame's incoming arguments against the signature `#{args[0]}` (n:m:o:r:m2:k:d:b). Place each argument into the matching local register. Raise ArgumentError if the count is wrong."
    end
  end
end
