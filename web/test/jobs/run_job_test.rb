require "test_helper"

class RunJobTest < ActiveSupport::TestCase
  test "a program that fails to compile marks the run failed with the error in the terminal" do
    run = make_run(source: "def broken(")

    RunJob.perform_now(run)

    run.reload
    assert_equal "failed", run.status
    assert_match(/compile/i, run.error)
    assert run.terminal_events.where(kind: "system").exists?
  end
end
