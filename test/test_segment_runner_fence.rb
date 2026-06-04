require "minitest/autorun"
require "stringio"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "platform"
require "segment_runner"

# The fixed-size-segment fence, no worker sentinel: the host infers a segment
# boundary from the work counter (next_frame_id advanced >= K past the
# segment's base). On a fence the runner re-bases the submitted sheet (via the
# pause handler) and re-dispatches the NEXT segment from it — never returning
# early. A later segment that reaches `done` ends the run normally.
class TestSegmentRunnerFence < Minitest::Test
  class FakePlatform
    include HumanRuby::Platform
    def teardown; end
  end

  class FakePolicy
    attr_reader :seeds

    def initialize(results)
      @results = results.dup
      @seeds = []
    end

    def acquire(segment:, seed_path: nil)
      @seeds << seed_path
      @results.shift
    end
  end

  class FakePause
    attr_reader :seeded

    def initialize
      @seeded = []
    end

    def prepare_segment_seed(path, base)
      @seeded << [path, base]
      HumanRuby::PauseHandler::Result.new(ok: true, error: nil)
    end
  end

  def result(sheet)
    HumanRuby::DispatchResult.new(
      dispatch_id: sheet, sheet_path: sheet, worker_id: "W",
      accepted_at: nil, submitted_at: nil, outcome: nil, comment: nil
    )
  end

  def runner_for(states, policy, pause, **opts)
    HumanRuby::SegmentRunner.new(
      FakePlatform.new, out: opts[:out] || StringIO.new, err: StringIO.new,
      reader: ->(path) { states.fetch(path) }, pause: pause, policy: policy,
      segment_frames: 2
    )
  end

  def test_fence_re_bases_and_continues_until_done
    # Segment 1 ends at a fence: no exit_code, but the odometer advanced from
    # base 0 to 2 (>= K). Segment 2 finishes the program.
    states = {
      "seg1.xlsx" => { "ok" => true, "exit_code" => nil, "done" => false,
                       "next_frame_id" => 2, "segment_base" => 0, "stdout" => [] },
      "seg2.xlsx" => { "ok" => true, "exit_code" => nil, "done" => true,
                       "next_frame_id" => 5, "segment_base" => 2, "stdout" => ["4"] }
    }
    policy = FakePolicy.new([result("seg1.xlsx"), result("seg2.xlsx")])
    pause = FakePause.new
    out = StringIO.new

    code = runner_for(states, policy, pause, out: out).run

    assert_equal 0, code, "a done segment ends the run with the program's exit code"
    assert_equal [["seg1.xlsx", 2]], pause.seeded,
      "the fence re-bases Segment_base_fid to the submitted odometer reading — no sentinel involved"
    assert_equal [nil, "seg1.xlsx"], policy.seeds,
      "segment 2 must be seeded from segment 1's submitted sheet"
    assert_equal "4\n", out.string, "stdout from the finishing segment is streamed"
  end

  def test_missing_next_frame_id_rebases_to_zero
    states = {
      "only.xlsx" => { "ok" => true, "exit_code" => nil, "done" => false,
                       "next_frame_id" => nil, "segment_base" => 0, "stdout" => [] },
      "done.xlsx" => { "ok" => true, "exit_code" => nil, "done" => true, "stdout" => [] }
    }
    policy = FakePolicy.new([result("only.xlsx"), result("done.xlsx")])
    pause = FakePause.new

    runner_for(states, policy, pause).run
    assert_equal [["only.xlsx", 0]], pause.seeded,
      "a workbook without the odometer falls back to base 0 rather than crashing"
  end

  # The validity guard (used by the real SegmentPolicy) must accept a fence
  # submission (counter advanced >= K) so it isn't retried as 'incomplete',
  # and reject a genuinely incomplete one (counter short of K, no done/exit).
  def test_reached_stop_accepts_fence_and_rejects_incomplete
    fence = { "ok" => true, "done" => false, "exit_code" => nil,
              "next_frame_id" => 4, "segment_base" => 2 }   # 4 - 2 >= 2
    short = { "ok" => true, "done" => false, "exit_code" => nil,
              "next_frame_id" => 3, "segment_base" => 2 }   # 3 - 2 < 2
    states = { "f.xlsx" => fence, "s.xlsx" => short }
    runner = runner_for(states, FakePolicy.new([]), FakePause.new)

    assert runner.send(:reached_stop?, result("f.xlsx")),
      "a fence (counter advanced >= K) is a valid stop, not a retry"
    refute runner.send(:reached_stop?, result("s.xlsx")),
      "a submission short of the segment size is incomplete -> not a stop"
  end
end
