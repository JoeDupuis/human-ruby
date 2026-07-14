require "test_helper"

class StdoutSyncTest < ActiveSupport::TestCase
  test "sync appends only lines the terminal does not have yet" do
    run = make_run
    sync = StdoutSync.new(run)

    sync.sync(["one", "two"])
    assert_equal %w[one two], run.terminal_events.where(kind: "stdout").order(:id).pluck(:body)

    sync.sync(["one", "two", "three"])
    assert_equal %w[one two three], run.terminal_events.where(kind: "stdout").order(:id).pluck(:body)

    sync.sync(["one", "two", "three"])
    assert_equal 3, run.terminal_events.where(kind: "stdout").count
  end

  test "dedup terminal writer skips lines already emitted by the live sync" do
    run = make_run
    StdoutSync.new(run).sync(["one", "two"])

    writer = TerminalWriter.new(run, dedup: true)
    writer.puts("one")
    writer.puts("two")
    writer.puts("three")

    assert_equal %w[one two three], run.terminal_events.where(kind: "stdout").order(:id).pluck(:body)
  end

  test "system events do not disturb the stdout cursor" do
    run = make_run
    run.terminal_events.create!(kind: "system", body: "segment 1 dispatched")
    StdoutSync.new(run).sync(["one"])

    writer = TerminalWriter.new(run, dedup: true)
    writer.puts("one")
    writer.puts("two")

    assert_equal %w[one two], run.terminal_events.where(kind: "stdout").order(:id).pluck(:body)
  end
end
