require "minitest/autorun"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "pricing"

class TestPricing < Minitest::Test
  def test_estimate_includes_the_video_and_reading_base
    pricing = HumanRuby::Pricing.new(base_time: 540, per_step_time: 6)
    assert_in_delta 540.0, pricing.estimate_seconds(0), 1e-9
    assert_in_delta 840.0, pricing.estimate_seconds(50), 1e-9
  end

  def test_estimate_minutes_rounds_up_with_a_one_minute_floor
    pricing = HumanRuby::Pricing.new(base_time: 0, per_step_time: 6)
    assert_equal 1, pricing.estimate_minutes(0)
    assert_equal 1, pricing.estimate_minutes(5)
    assert_equal 2, pricing.estimate_minutes(11)
    assert_equal 5, pricing.estimate_minutes(50)
  end

  def test_reward_is_hourly_rate_times_the_shown_estimate
    pricing = HumanRuby::Pricing.new(hourly_rate: 17.0, base_time: 540, per_step_time: 6)
    # 0 steps -> 9 min -> $17 * 9/60
    assert_equal "2.55", pricing.reward(0)
    # 100 steps -> 540 + 600 = 1140s = 19 min -> $17 * 19/60
    assert_equal 19, pricing.estimate_minutes(100)
    assert_equal "5.38", pricing.reward(100)
  end

  def test_reward_matches_seventeen_dollars_per_shown_minute
    pricing = HumanRuby::Pricing.new(hourly_rate: 17.0)
    [0, 25, 100, 500].each do |steps|
      minutes = pricing.estimate_minutes(steps)
      assert_in_delta 17.0 * minutes / 60.0, pricing.reward_amount(steps), 1e-9,
                      "reward must equal $17/hr of the shown #{minutes}-minute estimate"
    end
  end

  def test_default_base_time_bakes_in_seven_minutes_of_video
    assert_equal 420, HumanRuby::Pricing::DEFAULT_VIDEO_TIME
    assert_equal 540, HumanRuby::Pricing::DEFAULT_BASE_TIME
    assert_equal 10, HumanRuby::Pricing::DEFAULT_PER_STEP_TIME
    assert_in_delta 17.0, HumanRuby::Pricing::DEFAULT_HOURLY_RATE, 1e-9
  end

  def test_rate_and_times_are_overridable
    pricing = HumanRuby::Pricing.new(hourly_rate: 12.0, base_time: 60, per_step_time: 12)
    # 10 steps -> 60 + 120 = 180s = 3 min -> $12 * 3/60 = 0.60
    assert_equal 3, pricing.estimate_minutes(10)
    assert_equal "0.60", pricing.reward(10)
  end

  def test_max_steps_within_the_mturk_cap_at_default_rates
    pricing = HumanRuby::Pricing.new
    steps = pricing.max_steps_within(HumanRuby::Pricing::MTURK_REWARD_CAP)
    # $10 at $17/h buys 35 shown minutes; minus the 9-minute base -> 156 steps.
    assert_equal 156, steps
    assert_operator pricing.reward_amount(steps), :<=, 10.0
    assert_operator pricing.reward_amount(steps + 1), :>, 10.0
  end

  def test_max_steps_within_allows_an_exact_budget_fit
    pricing = HumanRuby::Pricing.new(hourly_rate: 12.0, base_time: 60, per_step_time: 60)
    # $1 at $12/h buys exactly 5 minutes; minus the 1-minute base -> 4 steps at $1.00 even.
    assert_equal 4, pricing.max_steps_within(1.0)
    assert_equal "1.00", pricing.reward(4)
    assert_operator pricing.reward_amount(5), :>, 1.0
  end

  def test_max_steps_within_goes_negative_when_the_base_time_busts_the_budget
    pricing = HumanRuby::Pricing.new(hourly_rate: 17.0, base_time: 3600, per_step_time: 10)
    assert_operator pricing.max_steps_within(10.0), :<, 0
  end
end
