require "minitest/autorun"
require "opcodes/base"
Dir[File.join(File.expand_path("../lib/opcodes", __dir__), "*.rb")].each do |f|
  require f unless f.end_with?("base.rb")
end

class TestOpcodes < Minitest::Test
  def render(op, args)
    klass = Opcodes::REGISTRY.fetch(op)
    klass.new(op: op, args: args).render
  end

  def render_with_context(op, args, context)
    klass = Opcodes::REGISTRY.fetch(op)
    klass.new({ op: op, args: args }, context).render
  end

  def test_loadi_8
    assert_equal "Set R3 to:\t123", render("LOADI8", ["R3", "123"])
  end

  def test_loadi__1
    assert_equal "Set R5 to:\t-1", render("LOADI__1", ["R5"])
  end

  def test_loadineg
    assert_equal "Set R5 to:\t-42", render("LOADINEG", ["R5", "42"])
  end

  def test_move
    assert_equal "Copy the value from R4 into R3:\t=Editable_R4", render("MOVE", ["R3", "R4"])
  end

  def test_loadself
    assert_equal "Copy the value from R0 (`self`) into R2:\t=Editable_R0", render("LOADSELF", ["R2"])
  end

  def test_send_no_kwargs
    body = render("SEND", ["R5", ":foo", "n=2"])
    assert_includes body, "Call-and-park ritual"
    assert_includes body, ":foo"
    assert_includes body, "return_into_reg:"
    assert_includes body, "R5"
  end

  def test_send_with_kwargs
    body = render("SEND", ["R5", ":foo", "n=1|nk=2"])
    assert_includes body, "Call-and-park ritual"
    assert_includes body, ":foo"
  end

  def test_send_zero_args
    body = render("SEND", ["R5", ":foo", "n=0"])
    refute_includes body, "Args:"
    assert_includes body, "Call-and-park ritual"
  end

  def test_send_resume_step_uses_dynamic_sheet_link
    body = render("SEND", ["R5", ":bar", "n=0"])
    assert_includes body, "Go to the"
    assert_includes body, "sheet and follow its instructions from step 0"
    assert_includes body, "HYPERLINK"
    assert_includes body, "Registry_IREPs"
    refute_includes body, "Click the new row's resume_link to jump"
  end

  def test_send_splat
    body = render("SEND", ["R5", ":foo", "n=*"])
    assert_includes body, "Call-and-park ritual"
    assert_includes body, ":foo"
  end

  def test_ssend
    body = render("SSEND", ["R3", ":foo", "n=1"])
    assert_includes body, ":foo on `self`"
    assert_includes body, "Call-and-park ritual"
    assert_includes body, "ObjectHeap_lookup_key"
  end

  def test_setiv
    body = render("SETIV", ["@lol", "R3"])
    assert_includes body, "Write instance variable @lol"
    assert_includes body, "On ObjectHeap"
    assert_includes body, "from R3"
  end

  def test_getiv
    body = render("GETIV", ["R2", "@lol"])
    assert_includes body, "Read instance variable @lol"
    assert_includes body, "On ObjectHeap"
    assert_includes body, "Write that value into R2"
  end

  def test_alias_colonizes_both_args
    body = render("ALIAS", [":new_name", "old_name"])
    assert_includes body, ":new_name"
    assert_includes body, ":old_name"
  end

  def test_array_two_arg_form
    body = render("ARRAY", ["R5", "3"])
    assert_includes body, "R5 through R7"
  end

  def test_array_three_arg_form
    body = render("ARRAY", ["R3", "R5", "2"])
    assert_includes body, "R5 through R6"
    assert_includes body, "Put it in R3"
  end

  def test_hash
    body = render("HASH", ["R5", "2"])
    assert_includes body, "2 pair"
    assert_includes body, "R5 through R8"
  end

  def test_jmp
    body = render("JMP", ["028"])
    assert_includes body, "address 028"
  end

  def test_jmp_renders_step_link_when_addr_known
    body = render_with_context("JMP", ["010"], { addr_to_step_num: { 10 => 4 } })
    assert_includes body, "Skip to step 4"
    assert_includes body, "{{STEP_LINK:4}}"
    refute_includes body, "address 010"
  end

  def test_jmpif
    body = render("JMPIF", ["R5", "035"])
    assert_includes body, "value in R5 is truthy"
    assert_includes body, "address 035"
  end

  def test_jmpif_renders_step_link_when_addr_known
    body = render_with_context("JMPIF", ["R5", "035"], { addr_to_step_num: { 35 => 12 } })
    assert_includes body, "value in R5 is truthy"
    assert_includes body, "skip to step 12"
    assert_includes body, "{{STEP_LINK:12}}"
  end

  def test_strcat_strips_parens
    body = render("STRCAT", ["R3", "(R4)"])
    assert_includes body, "R3"
    assert_includes body, "R4"
    assert_includes body, "Editable_R3 & Editable_R4"
    refute_includes body, "(R4)"
  end

  def test_setmcnst
    body = render("SETMCNST", ["(R4)::Bar", "R3"])
    assert_includes body, "constant Bar"
    assert_includes body, "module/class held in R4"
    assert_includes body, "value in R3"
  end

  def test_return
    body = render("RETURN", ["R3"])
    assert_includes body, "Return ritual"
    assert_includes body, "Editable_R3"
    assert_includes body, "▶"
  end

  def test_retnil
    body = render("RETNIL", [])
    assert_includes body, "Return ritual"
    assert_includes body, "nil"
  end

  def test_send_puts_one_arg
    body = render("SSEND", ["R3", ":puts", "n=1"])
    assert_includes body, "stdout"
    assert_includes body, "Editable_R4"
    assert_includes body, "Clear R3"
  end

  def test_send_puts_zero_args
    body = render("SSEND0", ["R3", ":puts"])
    assert_includes body, "blank row to the `stdout` sheet"
    assert_includes body, "Clear R3"
  end

  def test_send_puts_multi_args
    body = render("SSEND", ["R3", ":puts", "n=3"])
    assert_includes body, "stdout"
    assert_includes body, "TEXTJOIN"
    assert_includes body, "Editable_R4"
    assert_includes body, "Editable_R6"
  end

  def test_send_print
    body = render("SSEND", ["R3", ":print", "n=1"])
    assert_includes body, "stdout"
    assert_includes body, "no new row"
    assert_includes body, "Editable_R4"
  end

  def test_send_p_one_arg
    body = render("SSEND", ["R3", ":p", "n=1"])
    assert_includes body, "inspect-form"
    assert_includes body, "Editable_R4"
  end

  def test_send_p_zero_args
    body = render("SSEND0", ["R3", ":p"])
    assert_includes body, "Do nothing"
    assert_includes body, "Clear R3"
    refute_includes body, "blank line"
  end

  def test_send_to_s
    body = render("SEND0", ["R5", ":to_s"])
    assert_includes body, "Turn the value in R5 into text"
    assert_includes body, "Put the result in R5"
  end

  def test_send_to_i
    body = render("SEND0", ["R5", ":to_i"])
    assert_includes body, "Turn the value in R5 into a whole number"
  end

  def test_send_to_f
    body = render("SEND0", ["R5", ":to_f"])
    assert_includes body, "Turn the value in R5 into a decimal number"
  end

  def test_send_new_with_args
    body = render("SEND", ["R5", ":new", "n=2"])
    assert_includes body, "Make a new instance of the class held in the value in R5"
    assert_includes body, "values in R6..R7 as the args"
    assert_includes body, "`initialize` recipe"
    assert_includes body, "put the new instance in R5"
  end

  def test_send_new_no_args
    body = render("SEND0", ["R5", ":new"])
    assert_includes body, "Make a new instance"
    refute_includes body, "Pass the value"
  end

  def test_send_length
    body = render("SEND0", ["R5", ":length"])
    assert_includes body, "Count the items"
    assert_includes body, "Put the count in R5"
  end

  def test_send_size_aliases_length
    body = render("SEND0", ["R5", ":size"])
    assert_includes body, "Count the items"
  end

  def test_send_aref
    body = render("SEND", ["R5", ":[]", "n=1"])
    assert_includes body, "Look up index/key R6 in the value in R5"
    assert_includes body, "Put the value in R5"
  end

  def test_send_aset
    body = render("SEND", ["R5", ":[]=", "n=2"])
    assert_includes body, "set index/key R6 to the value in R7"
    assert_includes body, "put R7 in R5"
  end

  def test_send_push
    body = render("SEND", ["R5", ":<<", "n=1"])
    assert_includes body, "Append the value in R6"
    assert_includes body, "push for Array, concat for String"
  end

  def test_sendb_each
    body = render("SENDB", ["R5", ":each", "n=0"])
    assert_includes body, "For each item in the value in R5"
    assert_includes body, "run the block with that item"
  end

  def test_sendb_map
    body = render("SENDB", ["R5", ":map", "n=0"])
    assert_includes body, "Collect every block result into a new array"
  end

  def test_sendb_collect_aliases_map
    body = render("SENDB", ["R5", ":collect", "n=0"])
    assert_includes body, "Collect every block result into a new array"
  end

  def test_sendb_select
    body = render("SENDB", ["R5", ":select", "n=0"])
    assert_includes body, "Keep only the items where the block result is truthy"
  end

  def test_sendb_reject
    body = render("SENDB", ["R5", ":reject", "n=0"])
    assert_includes body, "Drop the items where the block result is truthy"
  end

  def test_sendb_times
    body = render("SENDB", ["R5", ":times", "n=0"])
    assert_includes body, "from `0` up to (but not including) the value in R5"
  end

  def test_sendb_find
    body = render("SENDB", ["R5", ":find", "n=0"])
    assert_includes body, "Stop at the first item whose block result is truthy"
  end

  def test_send_generic_fallback_for_unknown_method
    body = render("SEND", ["R5", ":bar", "n=1"])
    assert_includes body, ":bar on the receiver in R5"
    assert_includes body, "return_into_reg:"
    assert_includes body, "R5"
    assert_includes body, "Call-and-park ritual"
  end

  def test_sendb_generic_fallback_for_unknown_method
    body = render("SENDB", ["R5", ":bar", "n=0"])
    assert_includes body, ":bar on the receiver in R5"
    assert_includes body, "Call-and-park ritual"
  end

  def test_send_iteration_method_without_block_falls_through_generic
    body = render("SEND", ["R5", ":each", "n=0"])
    assert_includes body, ":each on the receiver in R5"
    assert_includes body, "Call-and-park ritual"
  end

  def test_enter_argc_check_excludes_optional_and_keyword_params
    # def bob(x, y = 1, lol: 123) compiles to ENTER 1:1:0:0:1:0:0:0
    body = render("ENTER", ["1:1:0:0:1:0:0:0"])
    assert_includes body, "argc OK (1 required)"
    assert_includes body, "expected 1)"
    assert_includes body, "1 required"
    assert_includes body, "1 optional"
    assert_includes body, "1 keyword"
    refute_includes body, "expected 3)"
    refute_includes body, "expected 2)"
  end

  def test_enter_strict_when_no_opt_no_rest
    body = render("ENTER", ["2:0:0:0:0:0:0:0"])
    assert_includes body, "expected 2)"
    assert_includes body, "= 2"
    refute_includes body, ">= 2"
  end

  def test_enter_lenient_when_opt_present
    body = render("ENTER", ["1:2:0:0:0:0:0:0"])
    assert_includes body, ">= 1"
  end

  def test_enter_post_rest_required_counts_toward_required
    body = render("ENTER", ["1:0:1:1:0:0:0:0"])
    assert_includes body, "argc OK (2 required)"
    assert_includes body, "rest splat"
    assert_includes body, "1 post-rest required"
  end

  def test_tdef_uses_register_cell_placeholder
    body = render("TDEF", ["R1", ":greet", "I[0]"])
    assert_includes body, "In Register R1 ({{REG_CELL:1}}), type:\t:greet"
    refute_includes body, "Editable_R1"
  end
end

