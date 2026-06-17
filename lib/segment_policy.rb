require "securerandom"
require_relative "budget_ledger"

module HumanRuby
  class SegmentPolicy
    class CapReached < StandardError; end
    class Crashed < StandardError; end

    def initialize(platform,
                   ledger: nil, pricing: nil, counter: nil, trace: nil,
                   max_attempts: 3, max_fails: 3, redundancy: 1,
                   hit_timeout: nil, poll_interval: 5,
                   reward: 0.0, valid: nil,
                   clock: nil, sleeper: nil, err: $stderr)
      @platform = platform
      @ledger = ledger || BudgetLedger.new
      @pricing = pricing
      @counter = counter
      @trace = trace
      @max_attempts = max_attempts
      @max_fails = max_fails
      @redundancy = [redundancy, 1].max
      @hit_timeout = hit_timeout
      @poll_interval = poll_interval
      @reward = reward
      @valid = valid || ->(result) { !result.sheet_path.nil? }
      @clock = clock || -> { Process.clock_gettime(Process::CLOCK_MONOTONIC) }
      @sleeper = sleeper || ->(secs) { sleep secs }
      @err = err
    end

    def acquire(segment:, seed_path: nil)
      steps = steps_for(seed_path)
      price = { reward: reward_for(steps), minutes: minutes_for(steps) }
      return acquire_blocking(segment, seed_path, price) unless @platform.respond_to?(:poll)

      open = {}
      attempts = 0
      failures = []
      timeout = @hit_timeout

      attempts += dispatch(open, segment, seed_path, @redundancy, attempts, price)

      loop do
        winner = collect(open)
        return settle_good(winner) if winner

        record_failures(open, failures, segment)
        crash!(failures, segment) if distinct_recent_fails(failures) >= @max_fails

        if open.empty? && attempts >= @max_attempts
          raise CapReached,
                "human-ruby: segment #{segment} hit the #{@max_attempts}-attempt cap without a good result"
        end

        attempts += escalate(open, segment, seed_path, attempts, timeout, price)
      end
    end

    private

    def steps_for(seed_path)
      return nil unless @counter

      @counter.count(seed_path)
    end

    def reward_for(steps)
      return @pricing.reward(steps) if @pricing && steps

      @reward
    end

    def minutes_for(steps)
      return nil unless @pricing && steps

      @pricing.estimate_minutes(steps)
    end

    def acquire_blocking(segment, seed_path, price)
      @ledger.authorize(cost: price[:reward])
      dispatch_id = SecureRandom.uuid
      handle = post(dispatch_id, seed_path, price)
      @ledger.charge(cost: price[:reward])
      @err&.puts "human-ruby: segment #{segment} dispatched as #{dispatch_id}"
      result = @platform.await(handle)
      @platform.settle(handle)
      result
    end

    def dispatch(open, segment, seed_path, count, attempts, price)
      launched = 0
      count.times do
        break if attempts + launched >= @max_attempts
        break unless @ledger.authorize(cost: price[:reward])

        dispatch_id = SecureRandom.uuid
        handle = post(dispatch_id, seed_path, price)
        @ledger.charge(cost: price[:reward])
        open[dispatch_id] = { handle: handle, posted_at: @clock.call }
        launched += 1
        @err&.puts "human-ruby: segment #{segment} dispatched as #{dispatch_id}"
      end
      launched
    end

    def post(dispatch_id, seed_path, price)
      @platform.post(
        dispatch_id: dispatch_id, seed_path: seed_path,
        reward: price[:reward], estimated_minutes: price[:minutes]
      )
    end

    def collect(open)
      open.each_value do |entry|
        result = @platform.poll(entry[:handle])
        next if result.nil?

        entry[:result] = result
        return entry if good?(result)
      end
      nil
    end

    def good?(result)
      return false if result.outcome == :stuck

      @valid.call(result)
    end

    def settle_good(entry)
      @platform.settle(entry[:handle])
      entry[:result]
    end

    def record_failures(open, failures, segment)
      open.reject! do |dispatch_id, entry|
        result = entry[:result]
        next false if result.nil?

        @platform.settle(entry[:handle])
        failures << { dispatch_id: dispatch_id, result: result }
        archive_failure(segment, dispatch_id, result)
        true
      end
    end

    def archive_failure(segment, dispatch_id, result)
      return unless @trace

      @trace.record(
        segment: segment,
        dispatch_id: dispatch_id,
        sheet_path: result.sheet_path,
        manifest: {
          worker_id: result.worker_id,
          accepted_at: result.accepted_at,
          submitted_at: result.submitted_at,
          outcome: result.outcome,
          comment: result.comment
        }
      )
    end

    def distinct_recent_fails(failures)
      seen = []
      failures.reverse_each do |fail|
        worker = fail[:result].worker_id
        seen << worker unless seen.include?(worker)
      end
      seen.length
    end

    def crash!(_failures, segment)
      raise Crashed,
            "human-ruby: segment #{segment} crashed after #{@max_fails} consecutive distinct-worker failures " \
            "(reports archived under the trace store)"
    end

    def escalate(open, segment, seed_path, attempts, timeout, price)
      return dispatch(open, segment, seed_path, 1, attempts, price) if open.empty?

      @sleeper.call(@poll_interval)
      return 0 if timeout.nil?

      now = @clock.call
      stalled = open.values.all? { |entry| now - entry[:posted_at] >= timeout }
      return 0 unless stalled

      dispatch(open, segment, seed_path, 1, attempts, price)
    end
  end
end
