require "minitest/autorun"
require_relative "../lib/bytecode_parser"
require_relative "../lib/instruction_generator"

class TestInstructionGenerator < Minitest::Test
  def setup
    @tmp_dir = File.join(__dir__, "..", "tmp")
    Dir.mkdir(@tmp_dir) unless Dir.exist?(@tmp_dir)
  end

  def parse_source(code, optimize: false)
    path = File.join(@tmp_dir, "test_ig_#{object_id}_#{rand(10000)}.rb")
    File.write(path, code)
    result = BytecodeParser.new(path, optimize: optimize).parse
    File.delete(path) if File.exist?(path)
    result
  end

  def generate(code, inputs: [], optimize: false)
    irep = parse_source(code, optimize: optimize)
    InstructionGenerator.new(irep, inputs: inputs).generate
  end

  def test_basic_arithmetic_output
    md = generate("puts 1 + 2")

    assert_includes md, "# Task Sheet"
    assert_includes md, "## Your Boxes"
    assert_includes md, "| Box | Label | Value |"
    assert_includes md, "## Steps"
    assert_includes md, "Write a number"
    assert_includes md, "**1**"
    assert_includes md, "**2**"
    assert_includes md, "Display"
    assert_includes md, "**Output Sheet**"
    assert_includes md, "**You're done! Stop here.**"
  end

  def test_registers_table
    md = generate("x = 5; y = 3; puts x * y")

    assert_includes md, "| Box 1 | x | |"
    assert_includes md, "| Box 2 | y | |"
    refute_includes md, "| R0 |"
  end

  def test_variables_and_multiply
    md = generate("x = 5; y = 3; puts x * y")

    assert_includes md, "Write the number **5**"
    assert_includes md, "Write the number **3**"
    assert_includes md, "Copy the value from Box"
    assert_includes md, "operation"
    assert_includes md, "Display"
  end

  def test_string_concatenation
    md = generate('puts "hello " + "world"')

    assert_includes md, "## Reference Sheet"
    assert_includes md, "| Ref 1 | hello  |"
    assert_includes md, "| Ref 2 | world |"
    assert_includes md, "Look up text"
    assert_includes md, "Look up **Ref 1**"
    assert_includes md, "Look up **Ref 2**"
    assert_includes md, "Stick together"
    assert_includes md, "Display"
  end

  def test_control_flow_with_jumps
    md = generate("x = 10; if x > 5 then puts \"big\" else puts \"small\" end")

    assert_includes md, "Write a number"
    assert_includes md, "**10**"
    assert_includes md, "**>** operation"
    assert_includes md, "Check and maybe skip"
    assert_includes md, "**nothing** or **false**"
    assert_includes md, "Skip ahead"
    assert_match(/skip to \*\*Step \d+\*\*/, md)
    assert_match(/Skip ahead to \*\*Step \d+\*\*/, md)
  end

  def test_jump_targets_resolve_to_step_numbers
    irep = parse_source("x = 10; if x > 5 then puts \"big\" else puts \"small\" end")
    md = InstructionGenerator.new(irep).generate

    refute_includes md, "Step ?"
  end

  def test_input_with_gets
    md = generate('x = gets; puts "You said: " + x', inputs: ["Alice"])

    assert_includes md, "## Input Values"
    assert_includes md, '1. "Alice"'
    assert_includes md, "**INPUT**"
    assert_includes md, "Input Values"
    assert_includes md, '"Alice"'
  end

  def test_input_without_prefilled_values
    md = generate('x = gets; puts x')

    assert_includes md, "**INPUT**"
    refute_includes md, "## Input Values"
  end

  def test_multiple_inputs
    md = generate("a = gets; b = gets; puts a + b", inputs: ["hello", "world"])

    assert_includes md, '1. "hello"'
    assert_includes md, '2. "world"'
    occurrences = md.scan("**INPUT**").length
    assert_equal 2, occurrences
  end

  def test_no_reference_sheet_when_no_pools
    md = generate("puts 1 + 2")

    refute_includes md, "## Reference Sheet"
  end

  def test_reference_sheet_when_pools_exist
    md = generate('puts "hello"')

    assert_includes md, "## Reference Sheet"
    assert_includes md, "| Ref 1 | hello |"
  end

  def test_negative_numbers
    md = generate("x = -5; puts x")

    assert_includes md, "**-5**"
  end

  def test_large_numbers
    md = generate("x = 1000; puts x")

    assert_includes md, "**1000**"
  end

  def test_step_numbering_is_sequential
    md = generate("puts 1 + 2")

    steps = md.scan(/### Step (\d+)/).map { |m| m[0].to_i }
    assert_equal steps, (1..steps.length).to_a
  end

  def test_stop_is_last_step
    md = generate("puts 42")

    lines = md.lines
    last_step_idx = lines.rindex { |l| l.start_with?("### Step") }
    assert_includes lines[last_step_idx], "Done"
    assert_includes lines[last_step_idx + 1], "**You're done! Stop here.**"
  end

  def test_loadnil
    md = generate("x = nil; puts x")

    assert_includes md, "**nothing**"
    refute_includes md, "**nil**"
  end

  def test_send_with_method_call
    md = generate('puts "hello " + "world"')

    assert_includes md, "Stick together"
  end

  def test_worksheet_structure_order
    md = generate('x = gets; puts x', inputs: ["test"])

    boxes_pos = md.index("## Your Boxes")
    output_pos = md.index("## Output Sheet")
    input_pos = md.index("## Input Values")
    steps_pos = md.index("## Steps")

    assert boxes_pos < output_pos
    assert output_pos < input_pos
    assert input_pos < steps_pos
  end

  def test_simple_interpolation_coalesced
    md = generate('name = "world"; puts "Hello, #{name}!"')

    assert_includes md, "Build text"
    assert_includes md, "start with `Hello, `"
    assert_includes md, "add the value of Box 1 (name)"
    assert_includes md, "add `!`"
    refute_includes md, "Combine text"
  end

  def test_interpolation_reduces_step_count
    md = generate('name = "world"; puts "Hello, #{name}!"')

    steps = md.scan(/### Step (\d+)/).map { |m| m[0].to_i }
    build_steps = md.scan(/Build text/).length
    assert_equal 1, build_steps
    assert steps.length < 10
  end

  def test_complex_interpolation_partial_coalesce
    md = generate('a = 1; b = 2; puts "#{a} + #{b} = #{a + b}"')

    assert_includes md, "Build text"
    assert_includes md, "take the value of Box 1 (a)"
    assert_includes md, "add ` + `"
    assert_includes md, "add the value of Box 2 (b)"
    assert_includes md, "add ` = `"
    assert_includes md, "Combine text"
  end

  def test_strcat_wording_for_non_coalesced
    md = generate('a = 1; b = 2; puts "#{a} + #{b} = #{a + b}"')

    assert_includes md, "Take the text in Box"
    assert_includes md, "add the text from Box"
    assert_includes md, "Keep the result in Box"
  end

  def test_interpolation_step_numbering_sequential
    md = generate('name = "world"; puts "Hello, #{name}!"')

    steps = md.scan(/### Step (\d+)/).map { |m| m[0].to_i }
    assert_equal steps, (1..steps.length).to_a
  end

  def test_interpolation_with_empty_initial_string
    md = generate('x = 42; puts "#{x}"')

    assert_includes md, "Build text"
    assert_includes md, "take the value of"
    refute_includes md, "start with"
  end

  def test_rescue_generates_error_handling_note
    md = generate('begin; raise "oops"; rescue => e; puts e.message; end')

    assert_includes md, "**If something goes wrong:**"
    assert_match(/During Steps \d+-\d+/, md)
    assert_match(/skip to Step \d+/, md)
  end

  def test_rescue_opcodes
    md = generate('begin; raise "oops"; rescue => e; puts e.message; end')

    assert_includes md, "Get error"
    assert_includes md, "Something went wrong"
    assert_includes md, "Check error type"
    assert_includes md, "**true** or **false**"
    assert_includes md, "Re-raise error"
  end

  def test_ensure_generates_cleanup_note
    md = generate('begin; puts "try"; rescue; puts "catch"; ensure; puts "finally"; end')

    assert_includes md, "**Cleanup:**"
    assert_match(/Whether they succeed or fail/, md)
  end

  def test_ensure_and_rescue_combined
    md = generate('begin; puts "try"; rescue; puts "catch"; ensure; puts "finally"; end')

    assert_includes md, "**If something goes wrong:**"
    assert_includes md, "**Cleanup:**"
    assert_includes md, "Get error"
    assert_includes md, "Re-raise error"
  end

  def test_typed_rescue
    md = generate('begin; x = 1 / 0; rescue ZeroDivisionError => e; puts "caught: " + e.message; end')

    assert_includes md, "**If something goes wrong:**"
    assert_includes md, "Check error type"
    assert_includes md, "Re-raise error"
  end

  def test_retry_generates_jmpuw
    md = generate('attempts = 0; begin; attempts = attempts + 1; raise "fail" if attempts < 3; puts attempts; rescue; retry; end')

    assert_includes md, "Jump"
    assert_includes md, "Jump to **Step"
  end

  def test_error_handling_note_before_steps
    md = generate('begin; raise "oops"; rescue => e; puts e.message; end')

    error_note_pos = md.index("**If something goes wrong:**")
    first_step_pos = md.index("### Step 1")
    assert error_note_pos < first_step_pos
  end

  def test_rescue_step_numbering_sequential
    md = generate('begin; raise "oops"; rescue => e; puts e.message; end')

    steps = md.scan(/### Step (\d+)/).map { |m| m[0].to_i }
    assert_equal steps, (1..steps.length).to_a
  end

  def test_no_error_handling_note_without_handlers
    md = generate("puts 1 + 2")

    refute_includes md, "**If something goes wrong:**"
    refute_includes md, "**Cleanup:**"
  end

  def test_method_definition_creates_recipe_card
    md = generate('def greet(name); puts "Hi " + name; end; greet("world")')

    refute_includes md, "Define method"
    assert_includes md, "Follow Recipe Card"
    assert_includes md, "**Recipe Card 1**"
    assert_includes md, "### Recipe Card 1: greet"
    assert_includes md, "Your starting values are in the boxes below."
  end

  def test_method_recipe_card_has_own_boxes
    md = generate('def greet(name); puts "Hi " + name; end; greet("world")')

    card_start = md.index("### Recipe Card 1: greet")
    card_boxes = md.index("| Box A | name |", card_start)
    assert card_boxes
  end

  def test_method_recipe_card_step_numbering
    md = generate('def greet(name); puts "Hi " + name; end; greet("world")')

    assert_match(/#### Step \d+/, md)
  end

  def test_method_return_wording
    md = generate("def add(a,b); a + b; end; puts add(2,3)")

    card_start = md.index("### Recipe Card 1: add")
    assert card_start
    return_pos = md.index("Done with this Recipe Card", card_start)
    assert return_pos
    assert_includes md[return_pos..], "Go back to where you came from"
  end

  def test_class_definition
    md = generate('class Dog; def speak; puts "Woof"; end; end; Dog.new.speak')

    refute_includes md, "Define class"
    refute_includes md, "Execute class body"
    assert_includes md, "Look up blueprint"
    assert_includes md, "Make a new Thing"
    assert_includes md, "## Recipe Cards"
    assert_includes md, "Recipe Card 1: speak (Dog)"
    assert_includes md, "The current Thing is a **Dog**."
  end

  def test_class_body_not_shown_as_recipe_card
    md = generate('class Dog; def speak; puts "Woof"; end; end; Dog.new.speak')

    refute_includes md, "Class: Dog"
    refute_includes md, "set up the `Dog` class"
  end

  def test_nested_method_in_class
    md = generate('class Dog; def speak; puts "Woof"; end; end; Dog.new.speak')

    assert_includes md, "### Recipe Card 1: speak (Dog)"
  end

  def test_class_body_return_not_shown
    md = generate('class Dog; def speak; puts "Woof"; end; end; Dog.new.speak')

    refute_includes md, "Done defining the class."
  end

  def test_block_with_each
    md = generate("[1,2,3].each { |x| puts x }")

    refute_includes md, "Prepare block"
    assert_includes md, "**Recipe Card 1**"
    assert_includes md, "Repeat for each item"
    assert_includes md, "For each item in Box 1"
    assert_includes md, "follow **Recipe Card 1** with that item"
    assert_includes md, "## Recipe Cards"
    assert_includes md, "### Recipe Card 1"
  end

  def test_block_recipe_card_boxes
    md = generate("[1,2,3].each { |x| puts x }")

    card_start = md.index("### Recipe Card 1")
    card_boxes = md.index("| Box A | x |", card_start)
    assert card_boxes
  end

  def test_block_return_wording
    md = generate("[1,2,3].each { |x| puts x }")

    card_start = md.index("### Recipe Card 1")
    assert card_start
    return_pos = md.index("Done with this Recipe Card", card_start)
    assert return_pos
  end

  def test_counter_class_multiple_methods
    md = generate('class Counter; def initialize; @count = 0; end; def inc; @count = @count + 1; end; def value; @count; end; end; c = Counter.new; c.inc; c.inc; puts c.value')

    assert_includes md, "Recipe Card 1: initialize (Counter)"
    assert_includes md, "Recipe Card 2: inc (Counter)"
    assert_includes md, "Recipe Card 3: value (Counter)"
  end

  def test_counter_class_instance_variables
    md = generate('class Counter; def initialize; @count = 0; end; def inc; @count = @count + 1; end; def value; @count; end; end; c = Counter.new; c.inc; c.inc; puts c.value')

    card_start = md.index("Recipe Card 1: initialize (Counter)")
    assert_includes md[card_start..], "Set property"
    assert_includes md[card_start..], "**count**"
  end

  def test_setiv_uses_properties_sheet
    md = generate('class Counter; def initialize; @count = 0; end; def inc; @count = @count + 1; end; def value; @count; end; end; c = Counter.new; c.inc; c.inc; puts c.value')

    card_start = md.index("Recipe Card 1: initialize (Counter)")
    card_end = md.index("### Recipe Card 2", card_start) || md.length
    init_section = md[card_start...card_end]
    assert_includes init_section, "current Thing's Properties Sheet"
    assert_includes init_section, "**count**"
    assert_includes init_section, "Box B"
  end

  def test_no_recipe_cards_for_simple_programs
    md = generate("puts 1 + 2")

    refute_match(/^---$/, md)
    refute_includes md, "## Recipe Cards"
  end

  def test_method_recipe_card_reference_sheet
    md = generate('def greet(name); puts "Hi " + name; end; greet("world")')

    card_start = md.index("### Recipe Card 1: greet")
    ref_pos = md.index("Reference Sheet for this Recipe Card", card_start)
    assert ref_pos
    assert_includes md[ref_pos..], "Hi "
  end

  def test_separator_before_recipe_cards
    md = generate('class Dog; def speak; puts "Woof"; end; end; Dog.new.speak')

    separators = md.scan("---").length
    assert separators >= 1
  end

  def test_optimized_constant_fold_fewer_steps
    noopt = generate("puts 1 + 2", optimize: false)
    opt = generate("puts 1 + 2", optimize: true)

    noopt_steps = noopt.scan(/### Step \d+/).length
    opt_steps = opt.scan(/### Step \d+/).length
    assert opt_steps < noopt_steps
  end

  def test_optimized_add_opcode
    md = generate("x = 5; y = 3; puts x + y", optimize: true)

    assert_includes md, "Add"
    assert_includes md, "Write the result in Box"
    refute_includes md, "**+** operation"
  end

  def test_optimized_addilv
    md = generate("i = 0; while i < 10; i = i + 1; end", optimize: true)

    assert_includes md, "Add a number"
    assert_includes md, "Add **1**"
    assert_includes md, "Compare"
    assert_includes md, "less than"
  end

  def test_optimized_worksheet_is_valid
    md = generate("puts 1 + 2", optimize: true)

    assert_includes md, "# Task Sheet"
    assert_includes md, "## Your Boxes"
    assert_includes md, "| Box | Label | Value |"
    assert_includes md, "## Steps"
    assert_includes md, "**You're done! Stop here.**"
  end

  def test_optimized_fizzbuzz
    md = generate(File.read("./tmp/fizzbuzz.rb"), optimize: true)

    assert_includes md, "# Task Sheet"
    assert_includes md, "Compare"
    assert_includes md, "Add a number"
    assert_includes md, "Add **1**"
    assert_includes md, "Display"
    assert_includes md, "**You're done! Stop here.**"
  end

  def test_each_iteration_instructions
    md = generate("[1,2,3].each { |x| puts x }")

    assert_includes md, "Repeat for each item"
    assert_includes md, "For each item in Box 1"
    assert_includes md, "follow **Recipe Card 1** with that item"
    assert_includes md, "write the original value back in Box 1"
  end

  def test_times_iteration_instructions
    md = generate("3.times { |i| puts i }")

    assert_includes md, "Repeat N times"
    assert_includes md, "from **0** up to (but not including) the number in Box 1"
    assert_includes md, "give the current number as the starting value"
    assert_includes md, "write the original number in Box 1"
  end

  def test_map_iteration_instructions
    md = generate("[1,2,3].map { |x| x * 2 }")

    assert_includes md, "Transform each item"
    assert_includes md, "Collect each result into a new list"
    assert_includes md, "Write the new list in Box 1"
  end

  def test_select_iteration_instructions
    md = generate("[1,2,3,4,5].select { |x| x > 2 }")

    assert_includes md, "Keep matching items"
    assert_includes md, "Keep only items where the result is **true**"
    assert_includes md, "Write the kept items as a new list"
  end

  def test_reject_iteration_instructions
    md = generate("[1,2,3].reject { |x| x > 2 }")

    assert_includes md, "Remove matching items"
    assert_includes md, "Remove items where the result is **true**"
    assert_includes md, "Write the remaining items as a new list"
  end

  def test_nested_blocks_iteration
    md = generate("[[1,2],[3,4]].each { |arr| arr.each { |x| puts x } }")

    assert_includes md, "### Recipe Card 1"
    assert_includes md, "### Recipe Card 2"
    assert_includes md, "follow **Recipe Card 1** with that item"
    assert_includes md, "follow **Recipe Card 2** with that item"
  end

  def test_nested_blocks_inner_has_iteration_step
    md = generate("[[1,2],[3,4]].each { |arr| arr.each { |x| puts x } }")

    card1_start = md.index("### Recipe Card 1")
    assert card1_start
    card1_text = md[card1_start..]
    assert_includes card1_text, "Repeat for each item"
    assert_includes card1_text, "follow **Recipe Card 2** with that item"
  end

  def test_hash_each_iteration
    md = generate("{a: 1, b: 2}.each { |k, v| puts k }")

    assert_includes md, "Repeat for each item"
    assert_includes md, "For each item in Box 1"
    assert_includes md, "### Recipe Card 1"
    card_start = md.index("### Recipe Card 1")
    assert_includes md[card_start..], "| Box A | k |"
    assert_includes md[card_start..], "| Box B | v |"
  end

  def test_collect_is_alias_for_map
    md = generate("[1,2,3].collect { |x| x + 1 }")

    assert_includes md, "Transform each item"
    assert_includes md, "Collect each result into a new list"
  end

  def test_non_iteration_sendb_unchanged
    md = generate("[1,2,3].sort_by { |x| -x }")

    assert_includes md, "Do an operation"
    assert_includes md, "**sort_by**"
  end

  def test_detect_iteration_instructions
    md = generate("[1,2,3].detect { |x| x > 1 }")

    assert_includes md, "Find one item"
    assert_includes md, "Stop at the first item where the result is **true**"
    assert_includes md, "If no item matches, write **nothing**"
  end

  def test_arycat_splat_in_array
    md = generate("x = [1, *[2,3], 4]")

    assert_includes md, "Join lists"
    assert_includes md, "Add all items from the list"
    assert_includes md, "Add to list"
  end

  def test_arypush_single
    md = generate("x = [1, *[2,3], 4]")

    assert_includes md, "Add to list"
    assert_includes md, "Add the value in Box"
    assert_includes md, "to the end of the list"
  end

  def test_apost_unpack
    md = generate("a, b, *c = *[1,2,3,4,5]")

    assert_includes md, "Unpack list"
    assert_includes md, "Skip the first"
    assert_includes md, "Keep the remaining items as a new list"
  end

  def test_range_inclusive
    md = generate("x = (1..5)")

    assert_includes md, "Create range"
    assert_includes md, "including the end value"
  end

  def test_range_exclusive
    md = generate("x = (1...5)")

    assert_includes md, "Create range"
    assert_includes md, "not including the end value"
  end

  def test_intern_dynamic_symbol
    md = generate('x = :"hello_#{1+2}"')

    assert_includes md, "Convert to name"
    assert_includes md, "is now a name"
  end

  def test_keyword_args
    md = generate('def greet(name:); puts name; end; greet(name: "world")')

    assert_includes md, "Get named value"
    assert_includes md, "**name**"
    assert_includes md, "Verify named values"
  end

  def test_keyword_args_with_default
    md = generate('def greet(name: "default"); puts name; end; greet(name: "world")')

    assert_includes md, "Check named value"
    assert_includes md, "**name**"
    assert_includes md, "**true** or **false**"
    assert_includes md, "Get named value"
    assert_includes md, "Verify named values"
  end

  def test_getupvar_and_setupvar
    md = generate("x = 0; 3.times { x = x + 1 }; puts x")

    card_start = md.index("### Recipe Card 1")
    assert card_start
    block_md = md[card_start..]
    assert_includes block_md, "Read outer value"
    assert_includes block_md, "outer Boxes"
    assert_includes block_md, "Write outer value"
  end

  def test_break_in_block
    md = generate("[1,2,3].each { |x| break if x == 2; puts x }")

    card_start = md.index("### Recipe Card 1")
    assert card_start
    block_md = md[card_start..]
    assert_includes block_md, "Break"
    assert_includes block_md, "Stop this Recipe Card early"
  end

  def test_return_blk_in_block
    md = generate("def find_it(arr); arr.each { |x| return x if x > 2 }; nil; end; puts find_it([1,2,3,4])")

    assert_includes md, "Return from recipe"
    assert_includes md, "go all the way back"
  end

  def test_alias_in_class
    md = generate('class Foo; def hello; "hi"; end; alias greet hello; end')

    assert_includes md, "Recipe Card 1: hello (Foo)"
  end

  def test_undef_in_class
    md = generate('class Foo; def hello; "hi"; end; undef hello; end')

    assert_includes md, "Recipe Card 1: hello (Foo)"
  end

  def test_getidx0_optimized
    md = generate("a = [1,2,3]; b = a[0]", optimize: true)

    assert_includes md, "Get first item"
    assert_includes md, "position 0"
  end

  def test_how_this_works_section
    md = generate("puts 42")

    assert_includes md, "## How This Works"
    assert_includes md, "numbered **Boxes**"
    assert_includes md, "**Output Sheet**"
    assert_includes md, "**nothing** means empty/no value"
  end

  def test_how_this_works_mentions_recipe_cards_when_present
    md = generate('def greet; "hi"; end; greet')

    assert_includes md, "**Recipe Cards** at the back"
  end

  def test_how_this_works_mentions_things_when_instance_vars
    md = generate('class Foo; def initialize; @x = 1; end; end; Foo.new')

    assert_includes md, "**Things**"
    assert_includes md, "**Properties Sheet**"
  end

  def test_new_creates_thing_with_properties_sheet
    md = generate('class Foo; def initialize; @x = 1; end; end; Foo.new')

    assert_includes md, "Make a new Thing"
    assert_includes md, "**Foo** blueprint"
    assert_includes md, "**Properties Sheet**"
    assert_includes md, "Recipe Card"
  end

  def test_getiv_uses_properties_sheet
    md = generate('class Foo; def initialize; @x = 1; end; def val; @x; end; end; Foo.new.val')

    card_start = md.index("Recipe Card 2: val (Foo)")
    assert card_start
    assert_includes md[card_start..], "current Thing's Properties Sheet"
    assert_includes md[card_start..], "**x**"
  end
end
