require "test_helper"

class ProgramCompilerTest < ActiveSupport::TestCase
  test "compiles a valid program to a workbook" do
    run = make_run(source: %(puts "hi"))

    xlsx = ProgramCompiler.new(run).compile
    assert File.exist?(xlsx)
    assert File.size(xlsx).positive?
  end

  test "raises on a program that does not compile" do
    run = make_run(source: "def broken(")

    assert_raises(ProgramCompiler::Error) do
      ProgramCompiler.new(run).compile
    end
  end
end
