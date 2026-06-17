require "json"
require "open3"
require "fileutils"
require "tmpdir"
require_relative "executor_env"

module HumanRuby
  class StepCounter
    class MeasureError < StandardError; end

    def count(_seed_path)
      raise NotImplementedError, "#{self.class}#count"
    end
  end

  class FixedStepCounter < StepCounter
    def initialize(steps)
      @steps = steps.to_i
    end

    def count(_seed_path)
      @steps
    end
  end

  class ExecutorStepCounter < StepCounter
    PROFILE_LABEL = "human-ruby-measure-lo-profile".freeze
    DEFAULT_MAX_STEPS = 100_000

    def initialize(out: $stderr, verbose: false, max_steps: DEFAULT_MAX_STEPS, runner: nil)
      @out = out
      @verbose = verbose
      @max_steps = max_steps
      @runner = runner || method(:measure)
    end

    def count(seed_path)
      raise MeasureError, "no seed sheet to measure" if seed_path.nil?

      if @verbose
        @out&.puts "human-ruby: measuring steps for #{File.basename(seed_path)} " \
                   "(test-running it in LibreOffice)..."
      end
      ticks = @runner.call(seed_path)
      @out&.puts "human-ruby: measured #{ticks} steps for #{File.basename(seed_path)}" if @verbose
      ticks
    end

    def parse_result(stdout)
      result = JSON.parse(stdout)
      unless result["stop_reached"] || result["segment_reached"]
        raise MeasureError,
              "couldn't measure the segment to completion (it may need stdin/extensions mid-run, " \
              "or it loops past the measure cap) — pass --steps N to price it manually"
      end
      Integer(result["ticks"])
    rescue JSON::ParserError, TypeError
      raise MeasureError, "the executor returned unparseable output while measuring the segment"
    end

    private

    def measure(seed_path)
      soffice = ExecutorEnv.find_soffice
      raise MeasureError, "LibreOffice (soffice) not found — pass --steps N to price manually" unless soffice

      profile = ExecutorEnv.ensure_profile(PROFILE_LABEL)
      workdir = Dir.mktmpdir("human-ruby-measure-")
      copy = File.join(workdir, "measure.xlsx")
      FileUtils.cp(seed_path, copy)
      parse_result(run_executor(soffice, profile, workdir, copy))
    ensure
      FileUtils.rm_rf(workdir) if workdir && Dir.exist?(workdir)
    end

    def run_executor(soffice, profile, workdir, xlsx)
      args = [
        ExecutorEnv::EXECUTOR_SCRIPT,
        "--xlsx", xlsx, "--soffice", soffice,
        "--profile", profile, "--workdir", workdir,
        "--max-steps", @max_steps.to_s
      ]
      stdout, stderr, status = Open3.capture3("python3", *args)
      raise MeasureError, "the measure executor failed: #{stderr.lines.last&.strip}" unless status.success?

      stdout
    end
  end
end
