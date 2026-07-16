require "test_helper"

class PremadeProgramTest < ActiveSupport::TestCase
  test "catalog entries are well-formed" do
    programs = PremadeProgram.all

    assert_operator programs.size, :>=, 1
    assert_equal programs.map(&:key), programs.map(&:key).uniq

    programs.each do |program|
      assert program.key.present?, "key missing"
      assert program.name.present?, "name missing for #{program.key}"
      assert_operator program.name.length, :<=, 60, "name too long for #{program.key}"
      assert program.blurb.present?, "blurb missing for #{program.key}"
      assert program.source.present?, "source missing for #{program.key}"
      assert program.steps.nil? || program.steps.is_a?(Integer), "steps must be nil or Integer for #{program.key}"
    end
  end

  test "sources are valid Ruby" do
    PremadeProgram.all.each do |program|
      assert RubyVM::InstructionSequence.compile(program.source), "source does not parse for #{program.key}"
    end
  end

  test "find returns the entry by key" do
    assert_equal "Hello, human", PremadeProgram.find("hello").name
    assert_nil PremadeProgram.find("nope")
  end
end
