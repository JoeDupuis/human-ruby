require "minitest/autorun"
require_relative "../lib/bytecode_parser"

class TestBytecodeParser < Minitest::Test
  def setup
    @tmp_dir = File.join(__dir__, "..", "tmp")
    Dir.mkdir(@tmp_dir) unless Dir.exist?(@tmp_dir)
  end

  def parse_source(code, optimize: false)
    path = File.join(@tmp_dir, "test_#{object_id}_#{rand(10000)}.rb")
    File.write(path, code)
    result = BytecodeParser.new(path, optimize: optimize).parse
    File.delete(path) if File.exist?(path)
    result
  end

  def test_hello_world
    result = parse_source('puts "hello world"')

    assert_equal 4, result[:nregs]
    assert_equal 1, result[:nlocals]
    assert_equal ["hello world"], result[:pools]
    assert_equal [:puts], result[:symbols]
    assert_equal({}, result[:local_vars])
    assert_empty result[:children]

    ops = result[:instructions].map { |i| i[:op] }
    assert_includes ops, "STRING"
    assert_includes ops, "SSEND"
    assert_includes ops, "RETURN"
    assert_includes ops, "STOP"
  end

  def test_arithmetic
    result = parse_source("x = 1; y = 2; puts x + y")

    assert_equal 7, result[:nregs]
    assert_equal 3, result[:nlocals]
    assert_empty result[:pools]
    assert_includes result[:symbols], :+
    assert_includes result[:symbols], :puts
    assert_equal({ 1 => "x", 2 => "y" }, result[:local_vars])

    first = result[:instructions].first
    assert_equal 1, first[:line]
    assert_equal 0, first[:addr]
    assert_equal "LOADI_1", first[:op]
    assert_equal ["R3"], first[:args]
    assert_equal "(1)", first[:comment]
  end

  def test_method_definition
    result = parse_source(<<~RUBY)
      def greet(name)
        puts "Hi " + name
      end
      greet("world")
    RUBY

    assert_equal 1, result[:children].length
    assert_includes result[:symbols], :greet
    assert_includes result[:pools], "world"

    child = result[:children].first
    assert_equal({ 1 => "name" }, child[:local_vars])
    assert_includes child[:symbols], :+
    assert_includes child[:symbols], :puts
    assert_includes child[:pools], "Hi "

    enter = child[:instructions].first
    assert_equal "ENTER", enter[:op]
  end

  def test_class_definition
    result = parse_source(<<~RUBY)
      class Dog
        def initialize(name)
          @name = name
        end

        def bark
          puts @name + " says woof!"
        end
      end

      d = Dog.new("Rex")
      d.bark
    RUBY

    assert_equal 1, result[:children].length

    class_body = result[:children].first
    assert_equal 2, class_body[:children].length

    init_method = class_body[:children][0]
    assert_equal({ 1 => "name" }, init_method[:local_vars])
    init_ops = init_method[:instructions].map { |i| i[:op] }
    assert_includes init_ops, "SETIV"

    bark_method = class_body[:children][1]
    bark_ops = bark_method[:instructions].map { |i| i[:op] }
    assert_includes bark_ops, "GETIV"
    assert_includes bark_method[:pools], " says woof!"
  end

  def test_block
    result = parse_source(<<~RUBY)
      [1, 2, 3].each do |x|
        puts x
      end
    RUBY

    assert_equal 1, result[:children].length
    assert_includes result[:symbols], :each

    block_ops = result[:instructions].map { |i| i[:op] }
    assert_includes block_ops, "BLOCK"
    assert_includes block_ops, "SENDB"

    block_child = result[:children].first
    assert_equal({ 1 => "x" }, block_child[:local_vars])
  end

  def test_conditionals
    result = parse_source(<<~RUBY)
      x = 10
      if x > 5
        puts "big"
      else
        puts "small"
      end
    RUBY

    assert_equal({ 1 => "x" }, result[:local_vars])
    assert_includes result[:pools], "big"
    assert_includes result[:pools], "small"

    ops = result[:instructions].map { |i| i[:op] }
    assert_includes ops, "JMPNOT"
    assert_includes ops, "JMP"
  end

  def test_array
    result = parse_source("a = [1,2,3]; puts a[0]")

    ops = result[:instructions].map { |i| i[:op] }
    assert_includes ops, "ARRAY"
    assert_includes result[:symbols], :[]
    assert_equal({ 1 => "a" }, result[:local_vars])
  end

  def test_hash
    result = parse_source("h = {a: 1, b: 2}; puts h[:a]")

    ops = result[:instructions].map { |i| i[:op] }
    assert_includes ops, "HASH"
    assert_includes result[:symbols], :a
    assert_includes result[:symbols], :b
  end

  def test_float_pool
    result = parse_source("x = 3.14; puts x * 2")

    assert_equal 1, result[:pools].length
    assert_match(/3\.14/, result[:pools].first)
  end

  def test_instruction_structure
    result = parse_source("puts 42")

    result[:instructions].each do |inst|
      assert_kind_of Integer, inst[:line]
      assert_kind_of Integer, inst[:addr]
      assert_kind_of String, inst[:op]
      assert_kind_of Array, inst[:args]
      assert(inst[:comment].nil? || inst[:comment].is_a?(String))
    end
  end

  def test_large_and_negative_integers
    result = parse_source("x = 1000; y = -5; puts x + y")

    ops = result[:instructions].map { |i| i[:op] }
    assert_includes ops, "LOADI16"
    assert_includes ops, "LOADINEG"
  end

  def test_nested_irep_tree_structure
    result = parse_source(<<~RUBY)
      def foo; end
      def bar; end
    RUBY

    assert_equal 2, result[:children].length
  end

  def test_while_loop
    result = parse_source('i = 0; while i < 5; puts i; i = i + 1; end')

    assert_equal({ 1 => "i" }, result[:local_vars])
    assert_includes result[:symbols], :<
    assert_includes result[:symbols], :+
    assert_includes result[:symbols], :puts

    ops = result[:instructions].map { |i| i[:op] }
    assert_includes ops, "JMPNOT"
    assert_includes ops, "JMP"
  end

  def test_nested_conditionals
    result = parse_source(<<~RUBY)
      x = 10
      if x > 5
        if x > 8
          puts "big"
        else
          puts "medium"
        end
      else
        puts "small"
      end
    RUBY

    assert_equal ["big", "medium", "small"], result[:pools]
    ops = result[:instructions].map { |i| i[:op] }
    assert_equal 2, ops.count { |o| o == "JMPNOT" }
    assert_operator ops.count { |o| o == "JMP" }, :>=, 2
  end

  def test_string_interpolation
    result = parse_source('name = "world"; puts "hello #{name}"')

    assert_equal ["world", "hello "], result[:pools]
    assert_equal({ 1 => "name" }, result[:local_vars])

    ops = result[:instructions].map { |i| i[:op] }
    assert_includes ops, "STRCAT"

    strcat = result[:instructions].find { |i| i[:op] == "STRCAT" }
    assert_equal ["R3", "R4"], strcat[:args]
  end

  def test_empty_string_pool
    result = parse_source('s = ""; puts "hello #{s}"')

    assert_equal ["", "hello "], result[:pools]
    empty_load = result[:instructions].find { |i| i[:op] == "STRING" && i[:args][1] == "L[0]" }
    assert_equal "", empty_load[:comment]
  end

  def test_rescue_catch_handlers
    result = parse_source('begin; raise "oops"; rescue => e; puts e.message; end')

    refute_nil result[:file]
    assert_equal 1, result[:catch_handlers].length
    handler = result[:catch_handlers].first
    assert_equal :rescue, handler[:type]
    assert_kind_of Integer, handler[:begin]
    assert_kind_of Integer, handler[:end]
    assert_kind_of Integer, handler[:target]

    ops = result[:instructions].map { |i| i[:op] }
    assert_includes ops, "EXCEPT"
    assert_includes ops, "RESCUE"
    assert_includes ops, "RAISEIF"
  end

  def test_multiple_catch_handlers
    result = parse_source(<<~RUBY)
      begin
        begin
          raise "inner"
        rescue => e
          puts e.message
        ensure
          puts "ensured"
        end
      rescue => e2
        puts "outer"
      end
    RUBY

    assert_operator result[:catch_handlers].length, :>=, 2
    types = result[:catch_handlers].map { |h| h[:type] }
    assert_includes types, :rescue
    assert_includes types, :ensure
  end

  def test_case_when
    result = parse_source(<<~RUBY)
      x = 2
      case x
      when 1; puts "one"
      when 2; puts "two"
      else; puts "other"
      end
    RUBY

    assert_equal ["one", "two", "other"], result[:pools]
    assert_includes result[:symbols], :===
    ops = result[:instructions].map { |i| i[:op] }
    assert_equal 2, ops.count { |o| o == "JMPIF" }
  end

  def test_range_iteration
    result = parse_source('(1..5).each { |i| puts i }')

    ops = result[:instructions].map { |i| i[:op] }
    assert_includes ops, "RANGE_INC"
    assert_includes ops, "BLOCK"
    assert_includes ops, "SENDB"
    assert_equal 1, result[:children].length

    block = result[:children].first
    assert_equal({ 1 => "i" }, block[:local_vars])
  end

  def test_multiple_methods
    result = parse_source(<<~RUBY)
      def add(a,b); a + b; end
      def mul(a,b); a * b; end
      puts add(2,3)
      puts mul(4,5)
    RUBY

    assert_equal 2, result[:children].length
    assert_includes result[:symbols], :add
    assert_includes result[:symbols], :mul

    add_child = result[:children][0]
    assert_equal({ 1 => "a", 2 => "b" }, add_child[:local_vars])
    assert_includes add_child[:symbols], :+

    mul_child = result[:children][1]
    assert_includes mul_child[:symbols], :*
  end

  def test_class_with_string_interpolation
    result = parse_source(<<~RUBY)
      class Dog
        def initialize(name)
          @name = name
        end

        def speak
          puts "Woof! I'm \#{@name}"
        end
      end
      Dog.new("Rex").speak
    RUBY

    class_body = result[:children].first
    speak_method = class_body[:children][1]
    assert_equal ["Woof! I'm "], speak_method[:pools]
  end

  def test_destructuring_assignment
    result = parse_source('a, b = 1, 2; puts a + b')

    assert_equal({ 1 => "a", 2 => "b" }, result[:local_vars])
    assert_includes result[:symbols], :+
    assert_includes result[:symbols], :puts
  end

  def test_strcat_has_register_arg
    result = parse_source('name = "world"; puts "hello #{name}"')

    strcat_insts = result[:instructions].select { |i| i[:op] == "STRCAT" }
    refute_empty strcat_insts

    strcat_insts.each do |inst|
      assert_equal 2, inst[:args].length, "STRCAT should have 2 args (dest and source register)"
      dest = inst[:args][0][/\AR(\d+)\z/, 1].to_i
      assert_equal "R#{dest + 1}", inst[:args][1]
    end
  end

  def test_optimized_constant_folding
    result = parse_source("puts 1 + 2", optimize: true)

    ops = result[:instructions].map { |i| i[:op] }
    assert_includes ops, "LOADI_3"
    refute_includes ops, "LOADI_1"
    refute_includes ops, "LOADI_2"
  end

  def test_optimized_add_opcode
    result = parse_source("x = 5; y = 3; puts x + y", optimize: true)

    ops = result[:instructions].map { |i| i[:op] }
    assert_includes ops, "ADD"
    refute_includes ops, "SEND"
  end

  def test_optimized_loop_uses_lt_and_addilv
    result = parse_source("i = 0; while i < 10; i = i + 1; end", optimize: true)

    ops = result[:instructions].map { |i| i[:op] }
    assert_includes ops, "LT"
    assert_includes ops, "ADDILV"
  end

  def test_optimized_fewer_instructions
    noopt = parse_source("puts 1 + 2", optimize: false)
    opt = parse_source("puts 1 + 2", optimize: true)

    assert opt[:instructions].length < noopt[:instructions].length
  end
end
