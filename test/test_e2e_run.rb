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

  # `"literal " + var` is everyday Ruby and the shape the web pool's own e2e
  # runs. Excel's `+` is arithmetic, so the concat has to resolve through the
  # `&` fallback or the step's value cell is #VALUE! and the walk wedges.
  def test_string_concat_with_plus_joins_literal_and_stdin
    assert_program source: %(puts "hello " + gets.chomp\n), stdin: "Joe\n", stdout: ["hello Joe"]
  end

  def test_gets_chomp_strips_trailing_newline
    # `gets.chomp` is the canonical idiom. Our `gets` already returns
    # without a trailing newline (cell-based), so chomp is a no-op for
    # the value coming out of gets — this test confirms the chomp
    # primitive resolves correctly under the e2e walker (no dispatch
    # to a non-existent `chomp` irep).
    assert_program source: "puts gets.chomp\n", stdin: "world\n", stdout: ["world"]
  end

  # Two `gets` calls consume two lines from the front of the piped
  # stdin — FIFO ordering. Each gets cycle drives one independent
  # pause/resume through Exit_code, and each pulls the NEXT line from
  # the watcher's $stdin. Stdin_data grows by one row per cycle, and
  # `INDEX(Stdin_data, COUNTA(Stdin_data))` always reads the latest
  # filled row — so the two `puts` calls echo the two lines in order.
  def test_multiple_gets_consume_stdin_in_order
    assert_program(
      source: "puts gets\nputs gets\n",
      stdin: "first\nsecond\n",
      stdout: ["first", "second"],
      max_steps: 500,
    )
  end

  # Recursion is the ONLY path that drives the _prep sheet (a freshly pushed
  # frame is not-ready, so the back-link routes through _prep to clear stale
  # notes, advance NextFrameId, and mark the frame ready before it runs).
  # The executor's walk_prep must find the single live step among the greyed
  # rows and act on it; a banner/layout shift or the grey-out collapsing every
  # row would strand the walker on _prep. This case exercises three nested
  # prep visits (fact 3→2→1) end-to-end.
  def test_recursion_walks_prep_sheet_to_completion
    src = <<~RUBY
      def fact(n)
        return 1 if n <= 1
        n * fact(n - 1)
      end
      puts fact(3)
    RUBY
    assert_program source: src, stdout: ["6"], max_steps: 300
  end

  # Regression for the number<text coercion runaway. The loop bound `n`
  # resolves to numeric-looking TEXT; web Excel (and LibreOffice's engine)
  # rank every number below every text, so without the order-comparison
  # VALUE() coercion `i < n` evaluates TRUE forever and the loop never exits.
  # The type-preserving executor keeps `n` as text (a faithful values-paste,
  # not the old int()-coercion), so --auto reproduces the runaway and this
  # guards the fix end-to-end. The correct walk finishes in ~46 ticks; the
  # max_steps cap means a regression runs away and FAILS at the cap rather
  # than locking the runner forever.
  def test_while_loop_with_text_bound_does_not_run_away
    src = <<~RUBY
      i = 0
      n = 3
      while i < n
        i = i + 1
      end
      puts i
    RUBY
    assert_program source: src, stdout: ["3"], max_steps: 90
  end

  # Regression for the equality-coercion bug (sibling of the order-comparison
  # guard above). Integer literals paste as TEXT while computed results
  # (`%`, `.length`, arithmetic) come back as NUMBERS, and Excel/LibreOffice
  # say `0 = "0"` is FALSE. Without VALUE() coercion on `==`/`!=`, every
  # `i % 3 == 0` misfires (FizzBuzz printed plain integers) and `n != 5`
  # inverts (Wordle's `guess.length != 5` computed `5 != 5` as TRUE and looped
  # forever). This pins both faces: a computed value must compare equal to a
  # literal, and `!=` against the matching literal must be false.
  def test_equality_coerces_computed_value_against_literal
    src = <<~RUBY
      puts "mod0"  if 6 % 3 == 0
      puts "len5"  if "abcde".length == 5
      puts "ne4"   if "abcde".length != 4
      puts "NOPE"  if "abcde".length != 5
    RUBY
    assert_program source: src, stdout: %w[mod0 len5 ne4], max_steps: 200
  end

  # Guard the other direction: the coercion must not collapse genuinely
  # unequal values. `nil == 0` and `"cat" == "dog"` must stay false (VALUE()
  # fails on non-numeric text and IFERROR keeps the original), so only the
  # true branch prints.
  def test_equality_still_distinguishes_unequal_values
    src = <<~RUBY
      puts "nil0" if nil == 0
      puts "cd"   if "cat" == "dog"
      puts "ok"   if 2 == 2
    RUBY
    assert_program source: src, stdout: ["ok"], max_steps: 150
  end

  # Regression for `rand(n)` returning a FLOAT (same text/number coercion
  # family as the equality bug). The integer literal `n` pastes as text, so the
  # formula's `n = INT(n)` integer-check compares text against number (FALSE)
  # and routes to the RAND()*n float branch — `rand(10)+1` then yields a
  # non-integer secret that an integer guess never `==`s (guess_number looped
  # forever). `rand(1)` is deterministic: the integer branch gives RANDBETWEEN
  # (0,0) = 0 exactly, whereas the float branch would print a decimal.
  def test_rand_with_integer_bound_returns_integer
    assert_program source: "puts rand(1)\n", stdout: ["0"], max_steps: 120
  end
end
