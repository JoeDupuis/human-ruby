require "test_helper"

class RunFlowTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  test "the landing page describes the VM and links to the GitHub repo" do
    get root_path
    assert_response :success
    assert_includes response.body, "https://github.com/JoeDupuis/human-ruby"
    assert_includes response.body, "file read/write and exec are not activated"
  end

  test "the submit form offers the premade programs with prefill data" do
    get root_path
    assert_response :success

    assert_select "select#premade_program[data-controller=prefill][data-action='prefill#apply']" do
      assert_select "option", PremadeProgram.all.size + 1
    end

    hello = PremadeProgram.find("hello")
    assert_select "option[value=hello][data-prefill-run-name=?]", hello.name
    assert_select "option[value=hello][data-prefill-run-source*=?]", "Hello from a human CPU"
    assert_select "option[value=fizzbuzz][data-prefill-run-source*=?]", "FizzBuzz"
  end

  # Programs with a measured step count advertise it; the ones that read stdin
  # run for a length that depends on what the user types, so they say so
  # instead of quoting a bogus number.
  test "the picker labels show step counts, or note input-dependent length" do
    get root_path
    assert_response :success

    assert_select "option[value=fizzbuzz]", text: /~447 steps/
    assert_select "option[value=guess_number]", text: /steps depend on your input/
  end

  test "submitting a program creates a run and enqueues the job" do
    assert_enqueued_with(job: RunJob) do
      post runs_path, params: { run: { name: "smoke", source: "puts 1", visibility: "pool", segment_steps: 0 } }
    end

    run = Run.sole
    assert_equal "pool", run.visibility
    assert_redirected_to run_path(run)

    follow_redirect!
    assert_includes response.body, "terminal_events"
  end

  test "a blank program is rejected" do
    assert_no_enqueued_jobs do
      post runs_path, params: { run: { name: "x", source: "", visibility: "pool" } }
    end
    assert_equal 422, response.status
  end

  test "a nameless run is rejected" do
    assert_no_enqueued_jobs do
      post runs_path, params: { run: { name: "", source: "puts 1", visibility: "pool" } }
    end
    assert_equal 422, response.status
  end

  test "a pool run shows a preparing spinner until a task is up, and between tasks" do
    run = make_run(visibility: "pool", status: "compiling")

    get run_path(run)
    assert_select ".task-card.preparing .spinner"
    assert_includes response.body, "Preparing your spreadsheet"

    segment = make_segment(run)
    get run_path(run)
    assert_select ".task-card.preparing", count: 0

    segment.update!(status: "settled")
    get run_path(run)
    assert_select ".task-card.preparing .spinner"
    assert_includes response.body, "the next task is coming up"

    run.update!(status: "succeeded")
    get run_path(run)
    assert_select ".task-card.preparing", count: 0
  end

  test "a pool run's task links open tasks#show in a new tab" do
    run = make_run(visibility: "pool", status: "running")
    segment = make_segment(run)

    get run_path(run)
    assert_select "a[href=?][target=_blank]", segment_path(segment), text: "open"
  end

  test "typing into the terminal queues stdin and echoes it" do
    run = make_run(status: "waiting_stdin")

    post run_stdin_lines_path(run), params: { body: "42" }
    assert_redirected_to run_path(run)

    assert_equal ["42"], run.stdin_lines.pending.map(&:body)
    assert_equal ["42"], run.terminal_events.where(kind: "stdin").pluck(:body)
  end

  test "stdin is rejected while the program is not asking for input" do
    run = make_run(status: "running")

    post run_stdin_lines_path(run), params: { body: "too early" }
    assert_redirected_to run_path(run)
    assert_empty run.stdin_lines
    assert_empty run.terminal_events
  end

  test "run page streams existing terminal output" do
    run = make_run(status: "succeeded")
    run.update!(exit_code: 0)
    run.terminal_events.create!(kind: "stdout", body: "Hello from a human CPU")

    get run_path(run)
    assert_includes response.body, "Hello from a human CPU"
    assert_includes response.body, "exit code 0"
  end

  test "one visitor can only submit so many programs in a row" do
    11.times { |i| post runs_path, params: { run: { name: "n#{i}", source: "puts 1", visibility: "pool", segment_steps: 0 } } }

    assert_redirected_to root_path
    assert_equal 10, Run.count
  end

  test "overlong stdin is cut to the limit" do
    run = make_run(status: "waiting_stdin")

    post run_stdin_lines_path(run), params: { body: "x" * 5_000 }
    assert_equal StdinLine::MAX_BODY_LENGTH, run.stdin_lines.sole.body.length
  end
end
