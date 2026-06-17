require "json"
require "open3"
require_relative "platform"
require_relative "pause_handler"
require_relative "segment_policy"
require_relative "vm_sentinels"

module HumanRuby
  class SegmentRunner
    include VmSentinels

    READER_SCRIPT = File.join(File.expand_path(__dir__), "spreadsheet_reader.py")

    def initialize(platform,
                   out: $stdout, err: $stderr, stdin: $stdin, verbose: false,
                   max_segments: 100, read_retries: 3,
                   reader: nil, pause: nil, sleeper: nil, poll_interval: 5,
                   trace: nil, policy: nil, ledger: nil, pricing: nil, counter: nil,
                   max_attempts: 3, max_fails: 3, hit_timeout: nil,
                   reward: 0.0, resume: nil, source_id: nil, checkpoint: nil,
                   segment_frames: 0, canonical_seed: nil)
      @platform = platform
      @out = out
      @err = err
      @stdin_io = stdin
      @verbose = verbose
      @max_segments = max_segments
      @read_retries = read_retries
      @segment_frames = segment_frames.to_i
      @canonical_seed = canonical_seed
      @reader = reader || method(:default_read_state)
      @pause = pause || PauseHandler.new
      @sleeper = sleeper || ->(secs) { sleep secs }
      @poll_interval = poll_interval
      @trace = trace
      @resume = resume
      @source_id = source_id
      @checkpoint = checkpoint
      @policy = policy || SegmentPolicy.new(
        platform, ledger: ledger, pricing: pricing, counter: counter, trace: trace,
                  max_attempts: max_attempts, max_fails: max_fails, hit_timeout: hit_timeout,
                  poll_interval: poll_interval, reward: reward, sleeper: @sleeper,
                  valid: method(:reached_stop?),
                  err: verbose ? err : nil
      )
    end

    def run
      printed = 0
      segment, seed_path, @stdin_consumed = resume_state

      loop do
        segment += 1
        if segment > @max_segments
          raise "human-ruby: gave up after #{@max_segments} segments without the program finishing"
        end

        result = @policy.acquire(segment: segment, seed_path: seed_path)

        state = read_state(result.sheet_path)
        printed = stream_stdout(state, printed)

        stdin_given = nil
        case state["exit_code"].to_s
        when STDIN_REQUEST
          stdin_given = handle_stdin(result.sheet_path)
          record_segment(segment, result, state, stdin_given)
          return 0 if stdin_given == :eof
        when EXTENSION_REQUEST
          handle_extension(state, result.sheet_path)
          record_segment(segment, result, state, stdin_given)
        else
          record_segment(segment, result, state, stdin_given)
          # Program ended (RETURN from main or `exit N`): return its code.
          if state["done"] || !blank_exit_code?(state["exit_code"])
            return exit_code_for(state["exit_code"])
          end

          # Otherwise this is a fixed-size-segment fence. The policy accepted
          # the submission (reached_stop? saw the work counter advance >= K
          # past the base), and the worker typed no sentinel — so re-base the
          # submitted sheet to the current odometer and let the loop re-seed
          # the next segment from it.
          prepare_segment_seed(result.sheet_path, state["next_frame_id"])
        end

        seed_path = result.sheet_path
        checkpoint(segment + 1, seed_path)
      end
    ensure
      @platform.teardown
    end

    private

    def resume_state
      return [0, @canonical_seed, 0] unless @checkpoint

      skip_consumed_stdin(@checkpoint.stdin_consumed)
      [@checkpoint.next_segment - 1, @checkpoint.sheet_path, @checkpoint.stdin_consumed]
    end

    def skip_consumed_stdin(count)
      count.times { @stdin_io.gets }
    end

    def checkpoint(next_segment, seed_path)
      return unless @resume

      @resume.checkpoint(
        next_segment: next_segment,
        stdin_consumed: @stdin_consumed,
        sheet_path: seed_path,
        source_id: @source_id
      )
    end

    def record_segment(segment, result, state, stdin_given)
      return unless @trace

      @trace.record(
        segment: segment,
        dispatch_id: result.dispatch_id,
        sheet_path: result.sheet_path,
        manifest: {
          worker_id: result.worker_id,
          accepted_at: result.accepted_at,
          submitted_at: result.submitted_at,
          exit_code: state["exit_code"],
          stdin_given: stdin_given_value(stdin_given),
          outcome: result.outcome,
          comment: result.comment
        }
      )
    end

    def stdin_given_value(stdin_given)
      return nil if stdin_given.nil?

      stdin_given != :eof
    end

    def read_state(sheet_path)
      @read_retries.times do
        state = @reader.call(sheet_path)
        return state if state["ok"]

        @sleeper.call(@poll_interval)
      end
      raise "human-ruby: could not read the worker's sheet after #{@read_retries} attempts (corrupt or still syncing)"
    end

    def reached_stop?(result)
      return false if result.sheet_path.nil?

      state = @reader.call(result.sheet_path)
      return false unless state.is_a?(Hash) && state["ok"]

      return true if state["done"] || !blank_exit_code?(state["exit_code"])

      fence_reached?(state)
    end

    # Fixed-size-segment fence: the work odometer advanced at least
    # `@segment_frames` frames past the segment's base. The worker types no
    # sentinel — the host infers the boundary from the counter the sheet
    # already tracks. Off (segment_frames == 0) → never a fence.
    def fence_reached?(state)
      return false unless @segment_frames.positive?

      (state["next_frame_id"].to_i - state["segment_base"].to_i) >= @segment_frames
    end

    def blank_exit_code?(code)
      code.nil? || code.to_s.strip.empty?
    end

    def prepare_segment_seed(sheet_path, next_frame_id)
      base = next_frame_id || 0
      result = @pause.prepare_segment_seed(sheet_path, base)
      raise "human-ruby: segment-seed write failed: #{result.error}" unless result.ok
    end

    def handle_stdin(sheet_path)
      line = @stdin_io.gets
      return :eof if line.nil?

      result = @pause.write_stdin(sheet_path, line.chomp)
      raise "human-ruby: stdin write failed: #{result.error}" unless result.ok

      @stdin_consumed += 1
      :ok
    end

    def handle_extension(state, sheet_path)
      request = state["extension"] || {}
      response, error = @pause.dispatch_extension(request["kind"], request["args"])
      result = @pause.write_extension(sheet_path, response, error)
      raise "human-ruby: extension write failed: #{result.error}" unless result.ok
    end

    def stream_stdout(state, printed)
      lines = state["stdout"] || []
      return printed if lines.length <= printed

      lines[printed..].each { |line| @out.puts(line) }
      @out.flush
      lines.length
    end

    def default_read_state(path)
      output, status = Open3.capture2(
        "python3", READER_SCRIPT, stdin_data: JSON.generate(path: path), err: File::NULL
      )
      return { "ok" => false, "error" => "reader process failed" } unless status.success?

      JSON.parse(output)
    rescue JSON::ParserError
      { "ok" => false, "error" => "reader returned invalid JSON" }
    end
  end
end
