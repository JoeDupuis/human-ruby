require "securerandom"
require_relative "budget_ledger"
require_relative "estimator"

module HumanRuby
  class SegmentPolicy
    class CapReached < StandardError; end
    class Crashed < StandardError; end

    DEFAULT_TIMEOUT = 600
    SECS_PER_STEP = 6

    def initialize(platform,
                   ledger: nil, estimator: nil, trace: nil,
                   max_attempts: 3, max_fails: 3, redundancy: 1,
                   hit_timeout: DEFAULT_TIMEOUT, poll_interval: 5,
                   reward: 0.0, valid: nil,
                   clock: nil, sleeper: nil, err: $stderr)
      @platform = platform
      @ledger = ledger || BudgetLedger.new
      @estimator = estimator || Estimator.new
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
      return acquire_blocking(segment, seed_path) unless @platform.respond_to?(:poll)

      open = {}
      attempts = 0
      failures = []
      timeout = timeout_for(seed_path)

      attempts += dispatch(open, segment, seed_path, @redundancy, attempts)

      loop do
        winner = collect(open)
        return settle_good(winner) if winner

        record_failures(open, failures, segment)
        crash!(failures, segment) if distinct_recent_fails(failures) >= @max_fails

        if open.empty? && attempts >= @max_attempts
          raise CapReached,
                "human-ruby: segment #{segment} hit the #{@max_attempts}-attempt cap without a good result"
        end

        attempts += escalate(open, segment, seed_path, attempts, timeout)
      end
    end

    private

    def acquire_blocking(segment, seed_path)
      @ledger.authorize(cost: @reward)
      dispatch_id = SecureRandom.uuid
      handle = @platform.post(dispatch_id: dispatch_id, seed_path: seed_path)
      @ledger.charge(cost: @reward)
      @err&.puts "human-ruby: segment #{segment} dispatched as #{dispatch_id}"
      result = @platform.await(handle)
      @platform.settle(handle)
      result
    end

    def dispatch(open, segment, seed_path, count, attempts)
      launched = 0
      count.times do
        break if attempts + launched >= @max_attempts
        break unless @ledger.authorize(cost: @reward)

        dispatch_id = SecureRandom.uuid
        handle = @platform.post(dispatch_id: dispatch_id, seed_path: seed_path)
        @ledger.charge(cost: @reward)
        open[dispatch_id] = { handle: handle, posted_at: @clock.call }
        launched += 1
        @err&.puts "human-ruby: segment #{segment} dispatched as #{dispatch_id}"
      end
      launched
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

    def escalate(open, segment, seed_path, attempts, timeout)
      return dispatch(open, segment, seed_path, 1, attempts) if open.empty?

      @sleeper.call(@poll_interval)
      now = @clock.call
      stalled = open.values.all? { |entry| now - entry[:posted_at] >= timeout }
      return 0 unless stalled

      dispatch(open, segment, seed_path, 1, attempts)
    end

    def timeout_for(seed_path)
      substeps = @estimator.estimate_substeps(seed_path)
      return @hit_timeout if substeps.nil?

      substeps * SECS_PER_STEP
    end
  end
end
