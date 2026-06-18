require "fileutils"
require "open3"
require "tmpdir"
require_relative "platform"
require_relative "executor_env"

module HumanRuby
  # A Platform that uses the dumb auto-executor as the "worker": each posted
  # segment is walked headlessly in LibreOffice to its fence (or to the
  # program's end), then handed straight back. Lets you watch a program segment
  # itself end-to-end locally — no humans, no MTurk, no cost. Same
  # SegmentRunner / fence / re-seed path as --mturk; only the worker differs.
  #
  # No `poll` method, so SegmentPolicy takes the synchronous (blocking) path.
  class LocalAutoPlatform
    include Platform

    PROFILE_LABEL = "human-ruby-local-auto-lo-profile".freeze

    attr_reader :segments

    def initialize(dir: nil, max_steps: 5000, out: $stderr, verbose: false)
      @dir = dir || Dir.mktmpdir("human-ruby-local-auto-")
      @max_steps = max_steps
      @out = out
      @verbose = verbose
      @segments = 0
      @soffice = ExecutorEnv.find_soffice
      raise "LibreOffice (soffice) not found — --auto needs it to walk the sheet" unless @soffice
      @profile = ExecutorEnv.ensure_profile(PROFILE_LABEL)
    end

    def post(dispatch_id:, seed_path: nil, reward: nil, estimated_minutes: nil)
      @segments += 1
      sheet = File.join(@dir, "segment-#{@segments}.xlsx")
      FileUtils.cp(seed_path, sheet)
      @out&.puts "human-ruby: auto-walking segment #{@segments}..." if @verbose
      walk(sheet)
      { dispatch_id: dispatch_id, sheet: sheet, segment: @segments }
    end

    def await(handle)
      DispatchResult.new(
        dispatch_id: handle[:dispatch_id], sheet_path: handle[:sheet],
        worker_id: "auto", accepted_at: nil, submitted_at: nil,
        outcome: nil, comment: nil
      )
    end

    def settle(_handle); end

    def teardown
      @out&.puts "human-ruby: auto-walk finished — #{@segments} segment(s)." if @verbose
      FileUtils.rm_rf(@dir) if @dir && Dir.exist?(@dir)
    end

    private

    def walk(xlsx)
      Dir.mktmpdir("local-auto-walk-") do |wd|
        args = [
          ExecutorEnv::EXECUTOR_SCRIPT,
          "--xlsx", xlsx, "--soffice", @soffice,
          "--profile", @profile, "--workdir", wd,
          "--max-steps", @max_steps.to_s
        ]
        _out, err, status = Open3.capture3("python3", *args)
        raise "auto executor failed: #{err.lines.last&.strip}" unless status.success?
      end
    end
  end
end
