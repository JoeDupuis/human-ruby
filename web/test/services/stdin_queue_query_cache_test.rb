require "test_helper"

# Reproduces the production hang: the runner's stdin poll executes inside the
# Rails executor (ActiveJob wraps jobs in it), which enables the query cache
# for that thread. The input row is inserted by a *different* thread (the web
# request), which never invalidates the job thread's cache — so a plain read
# spins on the cached "no input" answer forever. Non-transactional so the
# cross-thread insert is actually visible.
class StdinQueueQueryCacheTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  teardown { Run.destroy_all }

  test "the stdin poll sees input inserted by another thread despite the executor query cache" do
    run = Run.create!(name: "cache probe", source: "puts 1", visibility: "private", owner_id: "o", status: "running")

    polls = 0
    sleeper = lambda do |_secs|
      polls += 1
      raise "stdin poll is blind to the new line (stale query cache)" if polls > 10

      sleep 0.05
    end

    reader = Thread.new do
      Rails.application.executor.wrap do
        StdinQueue.new(run, sleeper: sleeper).gets
      end
    end

    sleep 0.3 # let the reader poll (and cache) the empty queue first
    run.stdin_lines.create!(body: "cross-thread")

    assert_equal "cross-thread\n", reader.value
  end
end
