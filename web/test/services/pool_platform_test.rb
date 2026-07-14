require "test_helper"

class PoolPlatformTest < ActiveSupport::TestCase
  setup do
    @run = make_run(visibility: "pool")
    @graph = FakeGraph.new(dir: Rails.root.join("tmp", "test_graph", SecureRandom.hex(4)).to_s)
    @platform = PoolPlatform.new(@run, graph: @graph, sleeper: ->(_secs) {})
    @seed = Rails.root.join("tmp", "seed-#{SecureRandom.hex(4)}.xlsx").to_s
    File.write(@seed, "fake workbook bytes")
  end

  test "post uploads the seed and creates an open segment with the edit link" do
    @platform.post(dispatch_id: "d-1", seed_path: @seed)

    segment = @run.segments.sole
    assert_equal "open", segment.status
    assert_equal 1, segment.position
    assert_equal "https://example.test/edit/item-1", segment.edit_url
    assert_equal "item-1", segment.item_id
  end

  test "poll returns nil until the segment is submitted, then harvests the sheet" do
    handle = @platform.post(dispatch_id: "d-1", seed_path: @seed)
    segment = @run.segments.sole

    assert_nil @platform.poll(handle)

    segment.claim_by("worker-a")
    assert_nil @platform.poll(handle)

    segment.reload.submit(outcome: "done", comment: "fun!")
    result = @platform.poll(handle)

    assert_equal "d-1", result.dispatch_id
    assert_equal "worker-a", result.worker_id
    assert_equal :done, result.outcome
    assert_equal "fun!", result.comment
    assert_equal "fake workbook bytes", File.read(result.sheet_path)
    assert_includes @graph.revoked, ["item-1", "perm-item-1"]
  end

  test "settle marks a submitted segment settled" do
    handle = @platform.post(dispatch_id: "d-1", seed_path: @seed)
    segment = @run.segments.sole
    segment.claim_by("worker-a")
    segment.reload.submit(outcome: "done")
    @platform.poll(handle)

    @platform.settle(handle)
    assert_equal "settled", segment.reload.status
  end

  test "teardown cancels unfinished segments and revokes their links" do
    @platform.post(dispatch_id: "d-1", seed_path: @seed)
    segment = @run.segments.sole

    @platform.teardown
    assert_equal "cancelled", segment.reload.status
    assert_includes @graph.revoked, ["item-1", "perm-item-1"]
  end

  test "a claimed segment streams new stdout lines live when the sheet changes" do
    platform = PoolPlatform.new(
      @run, graph: @graph, sleeper: ->(_secs) {},
      stdout_sync: StdoutSync.new(@run), peek: ->(_path) { ["partial output"] }
    )
    handle = platform.post(dispatch_id: "d-1", seed_path: @seed)
    segment = @run.segments.sole

    assert_nil platform.poll(handle)
    assert_empty @run.terminal_events.where(kind: "stdout"), "must not peek before the segment is claimed"

    segment.claim_by("worker-a")
    assert_nil platform.poll(handle)

    assert_equal ["partial output"], @run.terminal_events.where(kind: "stdout").pluck(:body)
  end

  test "harvest re-downloads until the sheet reads as a stop (autosave lag)" do
    downloads = 0
    stop_answers = [false, false, true]
    platform = PoolPlatform.new(
      @run, graph: @graph, sleeper: ->(_secs) { downloads += 0 },
      stop_check: ->(_path) { stop_answers.shift }
    )
    @graph.define_singleton_method(:download) do |item_id, path|
      downloads += 1
      FileUtils.cp(@uploads.fetch(item_id), path)
    end

    handle = platform.post(dispatch_id: "d-1", seed_path: @seed)
    segment = @run.segments.sole
    segment.claim_by("worker-a")
    segment.reload.submit(outcome: "done")

    result = platform.poll(handle)
    assert_equal :done, result.outcome
    assert_equal 3, downloads, "should refresh once per stop_check miss plus the initial download"
  end

  test "harvest does not wait for a stop when the worker is stuck" do
    checks = 0
    platform = PoolPlatform.new(
      @run, graph: @graph, sleeper: ->(_secs) {},
      stop_check: ->(_path) { checks += 1; false }
    )
    handle = platform.post(dispatch_id: "d-1", seed_path: @seed)
    segment = @run.segments.sole
    segment.claim_by("worker-a")
    segment.reload.submit(outcome: "stuck")

    result = platform.poll(handle)
    assert_equal :stuck, result.outcome
    assert_equal 0, checks
  end

  test "a claimed task auto-submits and harvests when the sheet reads as stopped" do
    platform = PoolPlatform.new(
      @run, graph: @graph, sleeper: ->(_secs) {}, stop_check: ->(_path) { true }
    )
    handle = platform.post(dispatch_id: "d-1", seed_path: @seed)
    segment = @run.segments.sole
    segment.claim_by("worker-a")

    result = platform.poll(handle)
    assert result, "expected the stopped sheet to auto-submit and harvest in one poll"
    assert_equal :done, result.outcome
    assert_equal "done", segment.reload.outcome
    assert_not_nil segment.submitted_at
  end

  test "a claimed task does not auto-submit while the sheet is mid-flight" do
    platform = PoolPlatform.new(
      @run, graph: @graph, sleeper: ->(_secs) {}, stop_check: ->(_path) { false }
    )
    handle = platform.post(dispatch_id: "d-1", seed_path: @seed)
    @run.segments.sole.claim_by("worker-a")

    assert_nil platform.poll(handle)
    assert_equal "claimed", @run.segments.sole.status
  end

  test "a private run's task is auto-claimed by the submitter" do
    run = make_run(visibility: "private", owner_id: "the-owner")
    platform = PoolPlatform.new(run, graph: @graph, sleeper: ->(_secs) {})

    platform.post(dispatch_id: "d-private", seed_path: @seed)

    segment = run.segments.sole
    assert_equal "claimed", segment.status
    assert_equal "the-owner", segment.claimant_id
    assert_not_nil segment.claimed_at
  end

  test "a pool run's task is posted open" do
    @platform.post(dispatch_id: "d-1", seed_path: @seed)
    assert_equal "open", @run.segments.sole.status
  end

  test "positions increment across posts" do
    @platform.post(dispatch_id: "d-1", seed_path: @seed)
    @platform.post(dispatch_id: "d-2", seed_path: @seed)

    assert_equal [1, 2], @run.segments.order(:position).pluck(:position)
  end
end
