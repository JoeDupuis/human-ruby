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

  # `gets` exercises the full pause-and-resume cycle:
  #   * Executor sets Exit_code = "stdin" (gets primitive's step 1).
  #   * Probe flips to "PAUSED" and the executor waits.
  #   * Watcher detects the sentinel, reads one line from the CLI's
  #     piped stdin, writes it into Stdin_data row 1, clears Exit_code.
  #   * Probe re-resolves to the next step (Set R[a]); executor walks on.
  #   * Set R[a] reads INDEX(Stdin_data, COUNTA(Stdin_data)) → "hello".
  #   * puts emits "hello".
  # If any of those legs is broken, this test catches it.
  def test_gets_reads_piped_stdin
    assert_program source: "puts gets\n", stdin: "hello\n", stdout: ["hello"]
  end

  def test_gets_chomp_strips_trailing_newline
    # `gets.chomp` is the canonical idiom. Our `gets` already returns
    # without a trailing newline (cell-based), so chomp is a no-op for
    # the value coming out of gets — this test confirms the chomp
    # primitive resolves correctly under the e2e walker (no dispatch
    # to a non-existent `chomp` irep).
    assert_program source: "puts gets.chomp\n", stdin: "world\n", stdout: ["world"]
  end
end
