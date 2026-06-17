require "minitest/autorun"
require "stringio"
require "json"
require "fileutils"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "segment_runner"
require "resume_store"

class TestResume < Minitest::Test
  class FakePlatform
    include HumanRuby::Platform

    attr_reader :log

    def initialize(sheet_dir:)
      @sheet_dir = sheet_dir
      @log = []
      @segment = 0
    end

    def post(dispatch_id:, seed_path: nil, reward: nil, estimated_minutes: nil)
      @segment += 1
      sheet = File.join(@sheet_dir, "filled-#{@segment}.xlsx")
      File.binwrite(sheet, "PK seg #{@segment}")
      @log << [:post, dispatch_id, seed_path]
      { dispatch_id: dispatch_id, segment: @segment, sheet: sheet }
    end

    def await(handle)
      @log << [:await, handle[:segment]]
      HumanRuby::DispatchResult.new(
        dispatch_id: handle[:dispatch_id], sheet_path: handle[:sheet],
        worker_id: "W#{handle[:segment]}", accepted_at: nil, submitted_at: nil,
        outcome: nil, comment: nil
      )
    end

    def settle(handle)
      @log << [:settle, handle[:segment]]
      true
    end

    def teardown
      @log << [:teardown]
      true
    end

    def seeds
      @log.select { |e| e.first == :post }.map { |e| e[2] }
    end
  end

  class FakePause
    def write_stdin(_path, _line)
      HumanRuby::PauseHandler::Result.new(ok: true, error: nil)
    end

    def dispatch_extension(_kind, _args)
      ["resp", ""]
    end

    def write_extension(_path, _resp, _err)
      HumanRuby::PauseHandler::Result.new(ok: true, error: nil)
    end
  end

  def setup
    @root = File.join(File.expand_path("../tmp", __dir__), "resume-#{Process.pid}-#{rand(1_000_000)}")
    FileUtils.mkdir_p(@root)
    @sheets = File.join(@root, "sheets")
    FileUtils.mkdir_p(@sheets)
    @traces = File.join(@root, "traces")
    @source = File.join(@root, "prog.rb")
    File.write(@source, "puts gets\nputs gets\n")
  end

  def teardown
    FileUtils.rm_rf(@root)
  end

  def ok(h) = h.merge("ok" => true)

  def build(states, platform:, resume:, stdin:, checkpoint: nil, source_id: nil)
    HumanRuby::SegmentRunner.new(
      platform, pause: FakePause.new, reader: ->(_p) { states.shift },
      sleeper: ->(_s) {}, out: StringIO.new, err: StringIO.new, stdin: stdin,
      resume: resume, source_id: source_id, checkpoint: checkpoint
    )
  end

  def test_source_id_is_content_addressed
    a = HumanRuby::ResumeStore.source_id(@source)
    b = HumanRuby::ResumeStore.source_id(@source)
    assert_equal a, b, "same file -> same id"

    other = File.join(@root, "other.rb")
    File.write(other, "puts 1\n")
    refute_equal a, HumanRuby::ResumeStore.source_id(other), "different content -> different id"
  end

  def test_source_id_nil_for_missing_or_blank
    assert_nil HumanRuby::ResumeStore.source_id(nil)
    assert_nil HumanRuby::ResumeStore.source_id("")
    assert_nil HumanRuby::ResumeStore.source_id(File.join(@root, "nope.rb"))
  end

  def test_checkpoint_round_trips_through_the_manifest
    store = HumanRuby::ResumeStore.new("run1", dir: @traces)
    sheet = File.join(@sheets, "filled-1.xlsx")
    File.binwrite(sheet, "PK seg 1")

    store.checkpoint(next_segment: 3, stdin_consumed: 2, sheet_path: sheet, source_id: "abc")

    manifest = JSON.parse(File.read(store.manifest_path))
    assert_equal "run1", manifest["run_id"]
    assert_equal 3, manifest["next_segment"]
    assert_equal 2, manifest["stdin_consumed"]
    assert_equal "checkpoint.xlsx", manifest["sheet"]
    assert_equal "abc", manifest["source_id"]

    assert File.exist?(store.checkpoint_sheet_path), "the canonical sheet is adopted under a stable name"
    assert_equal File.binread(sheet), File.binread(store.checkpoint_sheet_path), "checkpoint sheet is byte-identical"

    cp = HumanRuby::ResumeStore.load("run1", dir: @traces)
    assert_equal 3, cp.next_segment
    assert_equal 2, cp.stdin_consumed
    assert_equal store.checkpoint_sheet_path, cp.sheet_path
    assert_equal "abc", cp.source_id
  end

  def test_load_raises_when_no_manifest
    err = assert_raises(RuntimeError) { HumanRuby::ResumeStore.load("missing", dir: @traces) }
    assert_match(/no resume manifest/, err.message)
  end

  def test_runner_checkpoints_at_each_pause_boundary
    platform = FakePlatform.new(sheet_dir: @sheets)
    resume = HumanRuby::ResumeStore.new("run2", dir: @traces)
    source_id = HumanRuby::ResumeStore.source_id(@source)

    runner = build([
      ok("exit_code" => "stdin", "stdout" => [], "done" => false),
      ok("exit_code" => "stdin", "stdout" => [], "done" => false),
      ok("exit_code" => "0", "stdout" => [], "done" => true)
    ], platform: platform, resume: resume, source_id: source_id, stdin: StringIO.new("a\nb\n"))

    assert_equal 0, runner.run

    cp = HumanRuby::ResumeStore.load("run2", dir: @traces)
    assert_equal 3, cp.next_segment, "after two pause boundaries the next segment to run is 3"
    assert_equal 2, cp.stdin_consumed, "two stdin lines were consumed across the two pauses"
    assert_equal source_id, cp.source_id
    assert File.exist?(cp.sheet_path), "the last canonical checkpoint sheet is on disk"
  end

  def test_resumes_at_the_recorded_segment_seeding_from_the_checkpoint_sheet
    resume = HumanRuby::ResumeStore.new("run3", dir: @traces)
    source_id = HumanRuby::ResumeStore.source_id(@source)
    seed = File.join(@sheets, "boundary.xlsx")
    File.binwrite(seed, "PK at boundary")
    resume.checkpoint(next_segment: 2, stdin_consumed: 1, sheet_path: seed, source_id: source_id)

    cp = HumanRuby::ResumeStore.load("run3", dir: @traces)
    platform = FakePlatform.new(sheet_dir: @sheets)

    runner = build([
      ok("exit_code" => "0", "stdout" => ["done line"], "done" => true)
    ], platform: platform, resume: resume, source_id: source_id, checkpoint: cp,
       stdin: StringIO.new("a\nb\n"))

    assert_equal 0, runner.run
    assert_equal 1, platform.log.count { |e| e.first == :post }, "resume runs exactly the remaining segment"
    assert_equal [cp.sheet_path], platform.seeds, "the resumed segment seeds from the checkpoint sheet"
  end

  def test_resume_skips_already_consumed_stdin_lines
    resume = HumanRuby::ResumeStore.new("run4", dir: @traces)
    seed = File.join(@sheets, "boundary.xlsx")
    File.binwrite(seed, "PK at boundary")
    resume.checkpoint(next_segment: 2, stdin_consumed: 1, sheet_path: seed, source_id: nil)
    cp = HumanRuby::ResumeStore.load("run4", dir: @traces)

    platform = FakePlatform.new(sheet_dir: @sheets)
    written = []
    pause = Object.new
    pause.define_singleton_method(:write_stdin) do |_path, line|
      written << line
      HumanRuby::PauseHandler::Result.new(ok: true, error: nil)
    end

    stdin = StringIO.new("first\nsecond\n")
    runner = HumanRuby::SegmentRunner.new(
      platform, pause: pause, sleeper: ->(_s) {}, out: StringIO.new, err: StringIO.new,
      stdin: stdin, resume: resume, checkpoint: cp,
      reader: lambda { |_p|
        [
          ok("exit_code" => "stdin", "stdout" => [], "done" => false),
          ok("exit_code" => "0", "stdout" => [], "done" => true)
        ].shift
      }
    )

    assert_equal 0, runner.run
    assert_equal ["second"], written, "the first stdin line was already consumed pre-checkpoint and is skipped"
  end

  def test_resume_updates_the_checkpoint_for_further_boundaries
    resume = HumanRuby::ResumeStore.new("run5", dir: @traces)
    source_id = HumanRuby::ResumeStore.source_id(@source)
    seed = File.join(@sheets, "boundary.xlsx")
    File.binwrite(seed, "PK at boundary")
    resume.checkpoint(next_segment: 2, stdin_consumed: 1, sheet_path: seed, source_id: source_id)
    cp = HumanRuby::ResumeStore.load("run5", dir: @traces)

    platform = FakePlatform.new(sheet_dir: @sheets)
    runner = build([
      ok("exit_code" => "stdin", "stdout" => [], "done" => false),
      ok("exit_code" => "0", "stdout" => [], "done" => true)
    ], platform: platform, resume: resume, source_id: source_id, checkpoint: cp,
       stdin: StringIO.new("a\nb\n"))

    assert_equal 0, runner.run

    after = HumanRuby::ResumeStore.load("run5", dir: @traces)
    assert_equal 3, after.next_segment, "a new pause during resume advances the checkpoint"
    assert_equal 2, after.stdin_consumed, "the skipped line plus the newly consumed one are both counted"
  end
end
