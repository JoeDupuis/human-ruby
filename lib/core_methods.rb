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

  # Internal helper for `arr[range]`. The caller pre-resolves `start`
  # (post-negative-wrap) and `len` (post-exclusive, clamped >= 0) via
  # the inline formula in GETIDX/render_aref so this method stays a
  # plain loop. Builds the slice element-by-element using heap-aware
  # `<<` — scales linearly with the slice length, no static cap.
  def __slice(start, len)
    result = []
    i = 0
    while i < len
      result << self[start + i]
      i += 1
    end
    result
  end
end

# Source: mruby/mrblib/numeric.rb (Integer#times, ISO 15.2.8.3.22)
class Integer
  def times(&block)
    return to_enum(:times) unless block

    i = 0
    while i < self
      yield i
      i += 1
    end
    self
  end
end
