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

  def test_loadi_8
    assert_equal "Set R3 to 123.", render("LOADI8", ["R3", "123"])
  end

  def test_loadi__1
    assert_equal "Set R5 to -1.", render("LOADI__1", ["R5"])
  end

  def test_loadineg
    assert_equal "Set R5 to -42.", render("LOADINEG", ["R5", "42"])
  end

  def test_move
    assert_equal "Copy the value from R4 into R3.", render("MOVE", ["R3", "R4"])
  end

  def test_loadself
    assert_equal "Copy the value from R0 (`self`) into R2.", render("LOADSELF", ["R2"])
  end

  def test_send_no_kwargs
    body = render("SEND", ["R5", ":foo", "n=2"])
    assert_includes body, "Call :foo on the value in R5"
    assert_includes body, "2 positional args in R6..R7"
    assert_includes body, "Replace R5 with the return value"
    refute_includes body, "keyword"
  end

  def test_send_with_kwargs
    body = render("SEND", ["R5", ":foo", "n=1|nk=2"])
    assert_includes body, "1 positional arg in R6"
    assert_includes body, "2 keyword pairs"
  end

  def test_send_zero_args
    body = render("SEND", ["R5", ":foo", "n=0"])
    assert_includes body, "no positional args"
  end

  def test_send_splat
    body = render("SEND", ["R5", ":foo", "n=*"])
    assert_includes body, "splatted array of args"
  end

  def test_ssend
    body = render("SSEND", ["R3", ":puts", "n=1"])
    assert_includes body, "`self` (R0)"
    assert_includes body, "1 positional arg in R4"
  end

  def test_setiv
    body = render("SETIV", ["@lol", "R3"])
    assert_includes body, "@lol property"
    assert_includes body, "value in R3"
  end

  def test_getiv
    body = render("GETIV", ["R2", "@lol"])
    assert_includes body, "@lol property"
    assert_includes body, "Copy that value into R2"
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

  def test_jmpif
    body = render("JMPIF", ["R5", "035"])
    assert_includes body, "value in R5 is truthy"
    assert_includes body, "address 035"
  end

  def test_strcat_strips_parens
    body = render("STRCAT", ["R3", "(R4)"])
    assert_includes body, "value in R4"
    assert_includes body, "string in R3"
    refute_includes body, "(R4)"
  end

  def test_setmcnst
    body = render("SETMCNST", ["(R4)::Bar", "R3"])
    assert_includes body, "constant Bar"
    assert_includes body, "module/class held in R4"
    assert_includes body, "value in R3"
  end

  def test_return
    assert_includes render("RETURN", ["R3"]), "Hand the value in R3 back to the caller"
  end

  def test_retnil
    assert_includes render("RETNIL", []), "Hand nil"
  end
end

