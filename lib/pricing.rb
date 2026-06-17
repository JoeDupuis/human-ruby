module HumanRuby
  class Pricing
    DEFAULT_HOURLY_RATE = 17.0
    DEFAULT_VIDEO_TIME = 420
    DEFAULT_READ_TIME = 120
    DEFAULT_BASE_TIME = DEFAULT_VIDEO_TIME + DEFAULT_READ_TIME
    DEFAULT_PER_STEP_TIME = 10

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
  end
end
