module HumanRuby
  class Pricing
    DEFAULT_HOURLY_RATE = 17.0
    DEFAULT_VIDEO_TIME = 420
    DEFAULT_READ_TIME = 120
    DEFAULT_BASE_TIME = DEFAULT_VIDEO_TIME + DEFAULT_READ_TIME
    DEFAULT_PER_STEP_TIME = 10
    MTURK_REWARD_CAP = 10.0

    attr_reader :hourly_rate, :base_time, :per_step_time

    def initialize(hourly_rate: DEFAULT_HOURLY_RATE, base_time: DEFAULT_BASE_TIME,
                   per_step_time: DEFAULT_PER_STEP_TIME)
      @hourly_rate = hourly_rate.to_f
      @base_time = base_time.to_f
      @per_step_time = per_step_time.to_f
    end

    def estimate_seconds(steps)
      base_time + (per_step_time * steps.to_i)
    end

    def estimate_minutes(steps)
      [(estimate_seconds(steps) / 60.0).ceil, 1].max
    end

    def reward_amount(steps)
      hourly_rate * estimate_minutes(steps) / 60.0
    end

    def reward(steps)
      format("%.2f", reward_amount(steps))
    end

    # Largest step count whose reward stays within `budget` dollars. The reward
    # is billed per shown (ceil'd) minute, so cap the minutes first, then see
    # how many steps fit in them after the fixed base time. Negative when the
    # base time alone busts the budget.
    def max_steps_within(budget)
      minutes = (budget.to_f * 60.0 / hourly_rate).floor
      (((minutes * 60.0) - base_time) / per_step_time).floor
    end
  end
end
