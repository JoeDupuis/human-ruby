module Opcodes
  class Apost < Opcode
    handles "APOST"
    description "Destructure the trailing portion of the array in R[a] across R[a]..R[a+c]: R[a] becomes the splat (everything from index `b` up to length-`c`), and R[a+1]..R[a+c] receive the post-splat fixed elements."

    def render
      pre = args[1].to_i
      post = args[2].to_i
      first_post = reg_at(args[0], 1)
      last_post = reg_at(args[0], post)
      post_range = post == 1 ? first_post : "#{first_post}..#{last_post}"
      [set("Take the Array in #{args[0]}: copy elements at indexes #{pre}..(length-#{post + 1}) into a new Array and put it in #{args[0]}; copy the last #{post} element(s) into #{post_range}.", "")]
    end
  end
end
