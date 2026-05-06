class Counter
  def initialize(start)
    @count = start
  end

  def bump
    @count = @count + 1
    @count
  end
end

def repeat(n, c)
  return if n <= 0
  c.bump
  repeat(n - 1, c)
end

c = Counter.new(0)
repeat(3, c)
puts c.bump
