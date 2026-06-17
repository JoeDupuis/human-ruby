require "minitest/autorun"
require "stringio"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "segment_runner"
require "step_counter"

class TestMTurkRunner < Minitest::Test
  class FakePlatform
    include HumanRuby::Platform

    attr_reader :log

    def initialize(sheet_path: "prog.xlsx")
      @sheet_path = sheet_path
      @log = []
      @segment = 0
    end

    def post(dispatch_id:, seed_path: nil, reward: nil, estimated_minutes: nil)
      @segment += 1
      @log << [:post, dispatch_id, seed_path]
      { dispatch_id: dispatch_id, segment: @segment }
    end

    def await(handle)
      @log << [:await, handle[:segment]]
      HumanRuby::DispatchResult.new(
        dispatch_id: handle[:dispatch_id],
        sheet_path: @sheet_path,
        worker_id: "W#{handle[:segment]}",
        accepted_at: nil, submitted_at: nil,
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
  end

  class FakePause
    attr_reader :calls
    def initialize
      @calls = []
    end

    def write_stdin(_path, line)
      @calls << [:write_stdin, line]
      HumanRuby::PauseHandler::Result.new(ok: true, error: nil)
    end

    def dispatch_extension(kind, args)
      @calls << [:dispatch_extension, kind, args]
      ["resp", ""]
    end

    def write_extension(_path, resp, err)
      @calls << [:write_extension, resp, err]
      HumanRuby::PauseHandler::Result.new(ok: true, error: nil)
    end
  end

  class FakeTrace
    attr_reader :records
    def initialize
      @records = []
    end

    def record(segment:, dispatch_id:, sheet_path:, manifest:)
      @records << { segment: segment, dispatch_id: dispatch_id, sheet_path: sheet_path, manifest: manifest }
    end
  end

  class PollFakePlatform
    include HumanRuby::Platform

    attr_reader :log

    def initialize(results)
      @results = results.dup
      @log = []
      @map = {}
    end

    def post(dispatch_id:, seed_path: nil, reward: nil, estimated_minutes: nil)
      @log << [:post, dispatch_id, seed_path]
      @map[dispatch_id] = @results.shift
      { dispatch_id: dispatch_id }
    end

    def poll(handle)
      @map[handle[:dispatch_id]]
    end

    def settle(handle)
      @log << [:settle, handle[:dispatch_id]]
      true
    end

    def teardown
      @log << [:teardown]
      true
    end
  end

  def build(states, stdin: StringIO.new, out: StringIO.new, platform: nil, reader: nil, trace: nil, **opts)
    @platform = platform || FakePlatform.new
    @pause = FakePause.new
    @trace = trace
    @out = out
    r = reader || ->(_p) { states.shift }
    HumanRuby::SegmentRunner.new(
      @platform, pause: @pause, reader: r, sleeper: ->(_s) {},
      out: out, err: StringIO.new, stdin: stdin, trace: trace, **opts
    )
  end

  def ok(h) = h.merge("ok" => true)

  def test_extension_segment_then_done
    runner = build([
      ok("exit_code" => "extension", "extension" => { "kind" => "File.read", "args" => "/x" }, "stdout" => ["a"], "done" => false),
      ok("exit_code" => nil, "stdout" => ["a", "b"], "done" => true),
    ])
    assert_equal 0, runner.run
    assert_equal "a\nb\n", @out.string
    assert_equal 2, @platform.log.count { |e| e.first == :post }, "two segments -> two posts"
    assert_equal 2, @platform.log.count { |e| e.first == :settle }
    assert_equal 2, @platform.log.count { |e| e.first == :await }
    assert_equal [[:dispatch_extension, "File.read", "/x"], [:write_extension, "resp", ""]], @pause.calls
  end

  def test_stdin_segment_then_explicit_exit
    runner = build([
      ok("exit_code" => "stdin", "stdout" => [], "done" => false),
      ok("exit_code" => "0", "stdout" => ["ok"], "done" => true),
    ], stdin: StringIO.new("hello\n"))
    assert_equal 0, runner.run
    assert_equal [[:write_stdin, "hello"]], @pause.calls
  end

  def test_explicit_nonzero_exit_code_propagates
    runner = build([ok("exit_code" => "7", "stdout" => [], "done" => true)])
    assert_equal 7, runner.run
    assert_equal 1, @platform.log.count { |e| e.first == :post }, "single segment"
  end

  def test_auto_measure_first_segment_uses_the_canonical_workbook_not_nil
    measured = []
    counter = HumanRuby::ExecutorStepCounter.new(out: nil, runner: ->(seed) { measured << seed; 5 })
    runner = build([ok("exit_code" => "0", "stdout" => [], "done" => true)],
                   counter: counter, canonical_seed: "canonical.xlsx")
    assert_equal 0, runner.run
    assert_equal ["canonical.xlsx"], measured,
                 "segment 1 must measure the generated workbook; a nil seed would raise MeasureError and abort the run"
  end

  def test_each_segment_gets_a_distinct_dispatch_id
    runner = build([
      ok("exit_code" => "stdin", "stdout" => [], "done" => false),
      ok("exit_code" => nil, "stdout" => [], "done" => true),
    ], stdin: StringIO.new("x\n"))
    runner.run
    ids = @platform.log.select { |e| e.first == :post }.map(&:last)
    assert_equal 2, ids.length
    assert_equal ids.length, ids.uniq.length, "dispatch ids must be neutral and distinct per segment"
    assert_equal [[:write_stdin, "x"]], @pause.calls, "the stdin line was actually written into the result sheet"
  end

  def test_unreadable_sheet_aborts_without_looping
    runner = build([], reader: ->(_p) { { "ok" => false, "error" => "BadZipFile" } })
    err = assert_raises(RuntimeError) { runner.run }
    assert_match(/could not read the worker's sheet/, err.message)
    assert_equal 1, @platform.log.count { |e| e.first == :post }, "must NOT post a second segment on a bad read"
  end

  def test_stdin_eof_exits_cleanly
    runner = build([ok("exit_code" => "stdin", "stdout" => [], "done" => false)], stdin: StringIO.new(""))
    assert_equal 0, runner.run
    assert_equal 1, @platform.log.count { |e| e.first == :post }
    assert_empty @pause.calls, "EOF must not write a blank stdin line"
  end

  def test_teardown_always_runs
    runner = build([ok("exit_code" => "0", "stdout" => [], "done" => true)])
    runner.run
    assert_equal 1, @platform.log.count { |e| e.first == :teardown }
  end

  def test_teardown_runs_even_on_error
    runner = build([], reader: ->(_p) { raise "boom" })
    assert_raises(RuntimeError) { runner.run }
    assert_equal 1, @platform.log.count { |e| e.first == :teardown }
  end

  def test_gives_up_after_max_segments
    states = Array.new(5) { ok("exit_code" => "stdin", "stdout" => [], "done" => false) }
    runner = build(states, stdin: StringIO.new("a\nb\nc\nd\ne\n"), max_segments: 3)
    err = assert_raises(RuntimeError) { runner.run }
    assert_match(/gave up after 3 segments/, err.message)
  end

  def test_next_segment_seeds_from_the_winning_dispatchs_filled_sheet
    runner = build([
      ok("exit_code" => "stdin", "stdout" => [], "done" => false),
      ok("exit_code" => nil, "stdout" => [], "done" => true),
    ], stdin: StringIO.new("x\n"))
    runner.run
    seeds = @platform.log.select { |e| e.first == :post }.map { |e| e[2] }
    assert_nil seeds[0], "first segment has no seed -> platform uses the canonical workbook"
    assert_equal "prog.xlsx", seeds[1], "next segment seeds from the adopted filled copy of the prior dispatch"
  end

  def test_records_a_trace_per_segment
    trace = FakeTrace.new
    runner = build([
      ok("exit_code" => "stdin", "stdout" => [], "done" => false),
      ok("exit_code" => "0", "stdout" => ["ok"], "done" => true),
    ], stdin: StringIO.new("hi\n"), trace: trace)
    runner.run
    assert_equal 2, trace.records.length, "one trace per segment"
    assert_equal [1, 2], trace.records.map { |r| r[:segment] }
    assert(trace.records.all? { |r| r[:sheet_path] == "prog.xlsx" }, "each trace archives the filled sheet")
    assert_equal "W1", trace.records.first[:manifest][:worker_id]
    assert_equal true, trace.records.first[:manifest][:stdin_given], "stdin segment records the line was given"
    assert_equal "0", trace.records.last[:manifest][:exit_code]
  end

  def test_runs_without_a_trace_store
    runner = build([ok("exit_code" => "0", "stdout" => [], "done" => true)])
    assert_equal 0, runner.run
  end

  def test_incomplete_submission_is_retried_not_advanced_with_the_failed_sheet
    bad = HumanRuby::DispatchResult.new(
      dispatch_id: "d1", sheet_path: "incomplete.xlsx", worker_id: "W1",
      accepted_at: nil, submitted_at: nil, outcome: nil, comment: nil
    )
    good = HumanRuby::DispatchResult.new(
      dispatch_id: "d2", sheet_path: "done.xlsx", worker_id: "W2",
      accepted_at: nil, submitted_at: nil, outcome: nil, comment: nil
    )
    states = {
      "incomplete.xlsx" => { "ok" => true, "exit_code" => nil, "stdout" => [], "done" => false },
      "done.xlsx" => { "ok" => true, "exit_code" => "0", "stdout" => ["ok"], "done" => true }
    }
    platform = PollFakePlatform.new([bad, good])
    runner = build([], platform: platform, reader: ->(p) { states.fetch(p) })
    assert_equal 0, runner.run
    assert_equal 2, platform.log.count { |e| e.first == :post },
                 "a submission that never reached a STOP is retried, not advanced with the failed sheet"
  end
end
