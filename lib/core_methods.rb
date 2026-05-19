# Core library methods we faithfully step into (instead of short-circuiting).
#
# These bodies are compiled by mrbc exactly like the user program and
# stitched into the irep tree as real frames. Keep each method byte-for-byte
# identical to the matching mruby `mrblib/*.rb` source so the bytecode the
# human walks is the genuine mruby bytecode.
#
# Source: mruby/mrblib/array.rb (Array#each, ISO 15.2.12.5.10)

class Array
  def each(&block)
    return to_enum(:each) unless block

    idx = 0
    while idx < length
      yield self[idx]
      idx += 1
    end
    self
  end
end
