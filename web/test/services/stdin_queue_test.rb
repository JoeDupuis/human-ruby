require "test_helper"

class StdinQueueTest < ActiveSupport::TestCase
  test "gets returns a pending line with newline and consumes it" do
    run = make_run(status: "running")
    run.stdin_lines.create!(body: "hello")

    queue = StdinQueue.new(run, sleeper: ->(_secs) { flunk "should not sleep" })
    assert_equal "hello\n", queue.gets
    assert_empty run.stdin_lines.pending
    assert_equal "running", run.reload.status
  end

  test "gets parks the run on waiting_stdin until a line arrives" do
    run = make_run(status: "running")
    statuses = []
    sleeper = lambda do |_secs|
      statuses << run.reload.status
      run.stdin_lines.create!(body: "later")
    end

    queue = StdinQueue.new(run, sleeper: sleeper)
    assert_equal "later\n", queue.gets
    assert_equal ["waiting_stdin"], statuses
  end

  test "an eof line returns nil" do
    run = make_run(status: "running")
    run.stdin_lines.create!(body: "", eof: true)

    queue = StdinQueue.new(run, sleeper: ->(_secs) {})
    assert_nil queue.gets
  end

  test "lines are consumed in order" do
    run = make_run(status: "running")
    run.stdin_lines.create!(body: "first")
    run.stdin_lines.create!(body: "second")

    queue = StdinQueue.new(run, sleeper: ->(_secs) {})
    assert_equal "first\n", queue.gets
    assert_equal "second\n", queue.gets
  end
end
