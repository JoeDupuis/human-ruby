require_relative "e2e/harness"

# Real end-to-end tests: a dumb executor walks the generated spreadsheet
# the way a human would. See test/e2e/harness.rb for the gate and the
# unsandboxed-soffice requirement.
class TestE2ERun < E2ERunTest
  def test_puts_integer_literal
    assert_stdout ["1"], source: "puts 1\n"
  end

  def test_method_call_with_arg_and_addition
    src = <<~RUBY
      def test_add(value)
        1 + value
      end

      puts test_add(2)
    RUBY
    assert_stdout ["3"], source: src, max_steps: 200, trace: true
  end
end
