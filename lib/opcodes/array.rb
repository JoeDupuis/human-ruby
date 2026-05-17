module Opcodes
  class Array < Opcode
    handles "ARRAY"
    description "Build an Array from a contiguous range of registers and store it in R[a]. Two forms: 2-arg `ARRAY R[a] N` takes elements R[a]..R[a+N-1]; 3-arg `ARRAY R[a] R[b] N` takes elements R[b]..R[b+N-1] (this third form was OP_ARRAY2 internally)."

    def render
      if args.length == 2
        n = args[1].to_i
        return "Build an Array containing the values from #{args[0]} (#{n} elements). Set #{args[0]} to that Array.\t\t{{NAV_REG:#{args[0]}}}" if n.zero?
        last = reg_at(args[0], n - 1)
        "Build an Array containing the values in #{args[0]} through #{last} (#{n} elements). Set #{args[0]} to that Array.\t\t{{NAV_REG:#{args[0]}}}"
      else
        n = args[2].to_i
        last = reg_at(args[1], n - 1)
        "Build an Array containing the values in #{args[1]} through #{last} (#{n} elements). Set #{args[0]} to that Array.\t\t{{NAV_REG:#{args[0]}}}"
      end
    end
  end
end
