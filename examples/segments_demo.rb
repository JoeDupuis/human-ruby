def double(n)
  n * 2
end

i = 1
total = 0
while i <= 10
  total = total + double(i)
  puts total
  i = i + 1
end

puts "grand total:"
puts total
