require_relative "formula_eval/harness"

class TestFormulaEvalHarness < Minitest::Test
  def test_run_bang_kills_and_raises_loudly_on_timeout
    t = Time.now
    err = assert_raises(RuntimeError) do
      FormulaEval.run!("sleep", "30", label: "self-test", timeout: 1)
    end
    assert_operator (Time.now - t), :<, 6, "timeout must fire promptly"
    assert_match(/FORMULA-EVAL TIMEOUT: self-test exceeded 1s/, err.message)
    assert_equal 0, `ps -ax`.lines.count { |l| l.include?("sleep 30") },
      "the killed process group must leave no orphan child"
  end

  def test_run_stdin_bang_times_out_too
    err = assert_raises(RuntimeError) do
      FormulaEval.run_stdin!("sleep", "30", stdin: "x", label: "stdin-self", timeout: 1)
    end
    assert_match(/FORMULA-EVAL TIMEOUT: stdin-self exceeded 1s/, err.message)
  end

  def test_run_bang_happy_path_returns_output_and_status
    out, st = FormulaEval.run!("printf", "hi", label: "echo")
    assert_equal "hi", out
    assert_predicate st, :success?
  end
end
