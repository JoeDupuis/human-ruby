require "minitest/autorun"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "platform"
require "segment_policy"
require "pricing"
require "step_counter"
require "budget_ledger"

class TestSegmentPricing < Minitest::Test
  class RecordingPlatform
    include HumanRuby::Platform

    attr_reader :posts

    def initialize
      @posts = []
    end

    def post(dispatch_id:, seed_path: nil, reward: nil, estimated_minutes: nil)
      @posts << { dispatch_id: dispatch_id, seed_path: seed_path,
                  reward: reward, estimated_minutes: estimated_minutes }
      { dispatch_id: dispatch_id }
    end

    def poll(handle)
      HumanRuby::DispatchResult.new(
        dispatch_id: handle[:dispatch_id], sheet_path: "seg.xlsx", worker_id: "W1",
        accepted_at: nil, submitted_at: nil, outcome: :done, comment: nil
      )
    end

    def settle(_handle) = nil
    def teardown = nil
  end

  def build(platform, **opts)
    HumanRuby::SegmentPolicy.new(
      platform, poll_interval: 5, hit_timeout: 100,
      clock: -> { 0 }, sleeper: ->(_s) {}, err: nil, **opts
    )
  end

  def pricing
    HumanRuby::Pricing.new(hourly_rate: 17.0, base_time: 540, per_step_time: 6)
  end

  def test_fixed_count_prices_reward_and_estimate_from_steps
    platform = RecordingPlatform.new
    ledger = HumanRuby::BudgetLedger.new
    policy = build(platform, ledger: ledger, pricing: pricing,
                             counter: HumanRuby::FixedStepCounter.new(10))

    res = policy.acquire(segment: 1, seed_path: "seed.xlsx")

    assert_equal :done, res.outcome
    assert_equal 1, platform.posts.length
    assert_equal 10, platform.posts.first[:estimated_minutes], "estimate = (540s + 10 x 6s) = 10 min"
    assert_equal "2.83", platform.posts.first[:reward], "reward = $17/hr x 10 min"
    assert_in_delta 2.83, ledger.spent, 1e-9, "the ledger charges the real per-segment reward, not $0"
  end

  def test_auto_measured_count_drives_the_price
    platform = RecordingPlatform.new
    counter = HumanRuby::ExecutorStepCounter.new(out: nil, runner: ->(_seed) { 50 })
    policy = build(platform, pricing: pricing, counter: counter)

    policy.acquire(segment: 1, seed_path: "seed.xlsx")

    # 540s + 50 x 6s = 840s = 14 min -> $17/hr x 14 min
    assert_equal 14, platform.posts.first[:estimated_minutes]
    assert_equal "3.97", platform.posts.first[:reward]
  end

  def test_without_pricing_falls_back_to_a_flat_reward_and_no_estimate
    platform = RecordingPlatform.new
    policy = build(platform, reward: 0.05)

    policy.acquire(segment: 1, seed_path: "seed.xlsx")

    assert_equal 0.05, platform.posts.first[:reward]
    assert_nil platform.posts.first[:estimated_minutes]
  end
end
