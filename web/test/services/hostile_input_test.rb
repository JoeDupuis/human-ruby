require "test_helper"

class HostileInputTest < ActiveSupport::TestCase
  test "a workbook whose named range covers millions of cells reads as unreadable" do
    run = make_run
    path = ProgramCompiler.new(run).compile
    widened = system("python3", "-c", <<~PY, path)
      import sys, openpyxl
      wb = openpyxl.load_workbook(sys.argv[1])
      name = wb.defined_names["CallStack_irep"]
      name.attr_text = name.attr_text.split("!")[0] + "!$A$1:$CV$1048576"
      wb.save(sys.argv[1])
    PY
    assert widened

    assert_equal({}, SheetPeek.state(path))
    refute SheetPeek.stopped?(path)
  end

  test "an oversized program is rejected" do
    run = Run.new(name: "big", owner_id: "o", source: "a" * (Run::MAX_SOURCE_LENGTH + 1))

    refute run.valid?
    assert run.errors.of_kind?(:source, :too_long)
  end

  test "a compile that outlives its timeout leaves no processes behind" do
    run = make_run(source: "2000.times { |i| puts i }\n" + (1..350).map { |i| "def m#{i}(a)\n a+#{i}\nend" }.join("\n"))

    stub_const(ProgramCompiler, :TIMEOUT, 0.5) do
      error = assert_raises(ProgramCompiler::Error) { ProgramCompiler.new(run).compile }
      assert_includes error.message, "timed out"
    end
    sleep 0.2
    assert_empty `pgrep -f #{run.token}`
  end
end
