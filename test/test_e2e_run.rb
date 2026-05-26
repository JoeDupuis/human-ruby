require_relative "e2e/harness"

# Real end-to-end tests: the CLI runs in one process (generates xlsx,
# streams stdout, exits with the program's exit code) while the dumb
# executor walks the same xlsx in another. We assert on both views.
# See test/e2e/harness.rb for the gate and the unsandboxed-soffice
# requirement.
class TestE2ERun < E2ERunTest
  def test_puts_integer_literal
    assert_program source: "puts 1\n", stdout: ["1"]
  end

  def test_method_call_with_arg_and_addition
    src = <<~RUBY
      def test_add(value)
        1 + value
      end

      puts test_add(2)
    RUBY
    assert_program source: src, stdout: ["3"], max_steps: 200
  end
end
