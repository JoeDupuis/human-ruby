require "minitest/autorun"
require "stringio"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "platform"
require "segment_policy"

class TestSegmentRunnerPolicy < Minitest::Test
  class FakeClock
    def initialize
      @t = 0
    end

    def now
      @t
    end

    def advance(secs)
      @t += secs
    end
  end

  class FakePlatform
    include HumanRuby::Platform

    attr_reader :log

    def initialize(scripts)
      @scripts = scripts.dup
      @log = []
      @dispatches = {}
      @poll_counts = Hash.new(0)
    end

    def post(dispatch_id:, seed_path: nil, reward: nil, estimated_minutes: nil)
      @log << [:post, dispatch_id]
      script = @scripts.shift || ->(_p, _id) { nil }
      @dispatches[dispatch_id] = script
      { dispatch_id: dispatch_id }
    end

    def poll(handle)
      id = handle[:dispatch_id]
      @log << [:poll, id]
      @poll_counts[id] += 1
      @dispatches.fetch(id).call(@poll_counts[id], id)
    end

    def settle(handle)
      @log << [:settle, handle[:dispatch_id]]
      true
    end

    def teardown
      @log << [:teardown]
      true
    end

    def posts
      @log.count { |e| e.first == :post }
    end
  end

  def result(dispatch_id, outcome: nil, worker: "W", sheet: "seg.xlsx", comment: nil)
    HumanRuby::DispatchResult.new(
      dispatch_id: dispatch_id, sheet_path: sheet, worker_id: worker,
      accepted_at: nil, submitted_at: nil, outcome: outcome, comment: comment
    )
  end

  def never
    ->(_poll, _id) { nil }
  end

  def submits(outcome: nil, worker: "W", after: 1, sheet: "seg.xlsx", comment: nil)
    lambda do |poll, id|
      next nil if poll < after

      result(id, outcome: outcome, worker: worker, sheet: sheet, comment: comment)
    end
  end

  def build_policy(platform, clock, **opts)
    HumanRuby::SegmentPolicy.new(
      platform,
      poll_interval: 5, hit_timeout: 100,
      clock: -> { clock.now }, sleeper: ->(s) { clock.advance(s) },
      err: nil, **opts
    )
  end

  def test_first_good_submission_wins_without_escalating
    platform = FakePlatform.new([submits(outcome: :done, worker: "W1", after: 1)])
    clock = FakeClock.new
    policy = build_policy(platform, clock)

    res = policy.acquire(segment: 1)
    assert_equal :done, res.outcome
    assert_equal 1, platform.posts, "a clean first submission never posts a backup"
    assert_equal 1, platform.log.count { |e| e.first == :settle }, "the winning HIT is settled (paid)"
  end

  def test_no_backup_is_ever_posted_when_no_timeout_is_set
    platform = FakePlatform.new([submits(outcome: :done, worker: "W1", after: 6)])
    clock = FakeClock.new
    policy = build_policy(platform, clock, hit_timeout: nil)

    res = policy.acquire(segment: 1)
    assert_equal :done, res.outcome
    assert_equal 1, platform.posts, "with no hit-timeout, even a slow worker never triggers a backup HIT"
    assert clock.now >= 25, "the poll loop still paces itself while waiting (no busy-spin)"
  end

  def test_backup_timeout_is_independent_of_step_count
    counter = Object.new
    counter.define_singleton_method(:count) { |_seed| 1000 }
    platform = FakePlatform.new([submits(outcome: :done, worker: "W1", after: 6)])
    clock = FakeClock.new
    policy = build_policy(platform, clock, hit_timeout: nil, counter: counter)

    policy.acquire(segment: 1, seed_path: "seed.xlsx")
    assert_equal 1, platform.posts, "a 1000-step estimate must NOT shorten/define the backup timeout"
  end

  def test_timeout_adds_a_backup_without_cancelling_the_original
    platform = FakePlatform.new([
                                  never,
                                  submits(outcome: :done, worker: "W2", after: 1)
                                ])
    clock = FakeClock.new
    policy = build_policy(platform, clock, hit_timeout: 100)

    res = policy.acquire(segment: 1)
    assert_equal :done, res.outcome
    assert_equal 2, platform.posts, "the stalled original is joined by exactly one backup"
    refute_includes platform.log.map(&:first), :expire, "the original is NOT cancelled — just helped"
    assert clock.now >= 100, "the backup is only added after the timeout elapses"
  end

  def test_stuck_triggers_a_fresh_retry_to_a_new_worker
    platform = FakePlatform.new([
                                  submits(outcome: :stuck, worker: "W1", after: 1),
                                  submits(outcome: :done, worker: "W2", after: 1)
                                ])
    clock = FakeClock.new
    policy = build_policy(platform, clock)

    res = policy.acquire(segment: 1)
    assert_equal :done, res.outcome
    assert_equal "W2", res.worker_id
    assert_equal 2, platform.posts, "a :stuck submission is retried with a fresh dispatch"
    assert_equal 2, platform.log.count { |e| e.first == :settle }, "the stuck worker is still paid (good-faith)"
  end

  def test_invalid_on_arrival_is_treated_as_a_fail_and_retried
    platform = FakePlatform.new([
                                  submits(outcome: :done, worker: "W1", after: 1, sheet: nil),
                                  submits(outcome: :done, worker: "W2", after: 1, sheet: "seg.xlsx")
                                ])
    clock = FakeClock.new
    policy = build_policy(platform, clock)

    res = policy.acquire(segment: 1)
    assert_equal "W2", res.worker_id
    assert_equal 2, platform.posts, "a result with no sheet is invalid-on-arrival -> retried"
  end

  def test_attempt_cap_stops_the_segment
    platform = FakePlatform.new([
                                  submits(outcome: :stuck, worker: "W1", after: 1),
                                  submits(outcome: :stuck, worker: "W1", after: 1),
                                  submits(outcome: :stuck, worker: "W1", after: 1),
                                  submits(outcome: :stuck, worker: "W1", after: 1)
                                ])
    clock = FakeClock.new
    policy = build_policy(platform, clock, max_attempts: 3, max_fails: 99)

    assert_raises(HumanRuby::SegmentPolicy::CapReached) { policy.acquire(segment: 1) }
    assert_equal 3, platform.posts, "the per-segment cap stops dispatching at 3 attempts"
  end

  def test_three_consecutive_distinct_worker_fails_crash
    platform = FakePlatform.new([
                                  submits(outcome: :stuck, worker: "W1", after: 1),
                                  submits(outcome: :stuck, worker: "W2", after: 1),
                                  submits(outcome: :stuck, worker: "W3", after: 1)
                                ])
    clock = FakeClock.new
    policy = build_policy(platform, clock, max_attempts: 99, max_fails: 3)

    assert_raises(HumanRuby::SegmentPolicy::Crashed) { policy.acquire(segment: 1) }
  end

  def test_crash_dumps_failure_reports_to_the_trace_store
    trace = FakeTrace.new
    platform = FakePlatform.new([
                                  submits(outcome: :stuck, worker: "W1", after: 1, comment: "confused"),
                                  submits(outcome: :stuck, worker: "W2", after: 1, comment: "bad value"),
                                  submits(outcome: :stuck, worker: "W3", after: 1, comment: "lost")
                                ])
    clock = FakeClock.new
    policy = build_policy(platform, clock, max_attempts: 99, max_fails: 3, trace: trace)

    assert_raises(HumanRuby::SegmentPolicy::Crashed) { policy.acquire(segment: 4) }
    assert_equal 3, trace.records.length, "every good-faith failure is archived for debugging"
    assert_equal(%w[W1 W2 W3], trace.records.map { |r| r[:manifest][:worker_id] })
    assert_equal(["confused", "bad value", "lost"], trace.records.map { |r| r[:manifest][:comment] })
    assert(trace.records.all? { |r| r[:segment] == 4 })
  end

  def test_same_worker_repeated_fails_do_not_crash_but_hit_the_cap
    platform = FakePlatform.new([
                                  submits(outcome: :stuck, worker: "W1", after: 1),
                                  submits(outcome: :stuck, worker: "W1", after: 1),
                                  submits(outcome: :stuck, worker: "W1", after: 1)
                                ])
    clock = FakeClock.new
    policy = build_policy(platform, clock, max_attempts: 3, max_fails: 3)

    assert_raises(HumanRuby::SegmentPolicy::CapReached) do
      policy.acquire(segment: 1)
    end
  end

  def test_budget_ceiling_pauses_and_can_abort_before_posting
    require "budget_ledger"
    ledger = HumanRuby::BudgetLedger.new(max_hits: 0, out: StringIO.new)
    platform = FakePlatform.new([submits(outcome: :done, worker: "W1", after: 1)])
    clock = FakeClock.new
    policy = build_policy(platform, clock, ledger: ledger)

    assert_raises(HumanRuby::BudgetLedger::Aborted) { policy.acquire(segment: 1) }
    assert_equal 0, platform.posts, "budget is checked BEFORE the post — nothing is dispatched"
  end

  def test_budget_ceiling_blocks_a_backup_so_aggressive_timeout_cannot_overspend
    require "budget_ledger"
    answers = ["abort"]
    ledger = HumanRuby::BudgetLedger.new(max_hits: 1, prompt: -> { answers.shift }, out: StringIO.new)
    platform = FakePlatform.new([
                                  submits(outcome: :done, worker: "W1", after: 5)
                                ])
    clock = FakeClock.new
    policy = build_policy(platform, clock, ledger: ledger, hit_timeout: 10, max_attempts: 3)

    assert_raises(HumanRuby::BudgetLedger::Aborted) { policy.acquire(segment: 1) }
    assert_equal 1, platform.posts, "the ceiling stops the timeout backup from being posted"
  end

  class FakeTrace
    attr_reader :records

    def initialize
      @records = []
    end

    def record(segment:, dispatch_id:, sheet_path:, manifest:)
      @records << { segment: segment, dispatch_id: dispatch_id, sheet_path: sheet_path, manifest: manifest }
    end
  end
end
