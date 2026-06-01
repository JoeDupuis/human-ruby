require "minitest/autorun"
require "stringio"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "platform"
require "segment_runner"

# The fixed-size-segment fence: when a worker submits with Exit_code ==
# "segment", the runner must clear the sentinel + advance Segment_base_fid on
# the submitted sheet (via the pause handler) and re-dispatch the NEXT segment
# seeded from that same sheet — never returning early. A later segment that
# reaches `done` ends the run normally.
class TestSegmentRunnerFence < Minitest::Test
  class FakePlatform
    include HumanRuby::Platform
    def teardown; end
  end

  # Returns scripted DispatchResults, one per acquire, recording the seed_path
  # it was asked to continue from.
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

  def test_segment_sentinel_re_seeds_and_continues_until_done
    # Segment 1 ends at a fence (Exit_code == "segment", odometer at 2);
    # segment 2 finishes the program.
    states = {
      "seg1.xlsx" => { "ok" => true, "exit_code" => "segment", "next_frame_id" => 2,
                       "stdout" => [], "done" => false },
      "seg2.xlsx" => { "ok" => true, "exit_code" => nil, "next_frame_id" => 5,
                       "stdout" => ["4"], "done" => true }
    }
    policy = FakePolicy.new([result("seg1.xlsx"), result("seg2.xlsx")])
    pause = FakePause.new
    out = StringIO.new

    runner = HumanRuby::SegmentRunner.new(
      FakePlatform.new, out: out, err: StringIO.new,
      reader: ->(path) { states.fetch(path) }, pause: pause, policy: policy
    )

    code = runner.run

    assert_equal 0, code, "a done segment ends the run with the program's exit code"
    assert_equal [["seg1.xlsx", 2]], pause.seeded,
      "the fence must clear the sentinel + set Segment_base_fid to the submitted odometer reading"
    assert_equal [nil, "seg1.xlsx"], policy.seeds,
      "segment 2 must be seeded from segment 1's submitted sheet"
    assert_equal "4\n", out.string, "stdout from the finishing segment is streamed"
  end

  def test_missing_next_frame_id_defaults_base_to_zero
    states = {
      "only.xlsx" => { "ok" => true, "exit_code" => "segment", "next_frame_id" => nil,
                       "stdout" => [], "done" => false },
      "done.xlsx" => { "ok" => true, "exit_code" => nil, "stdout" => [], "done" => true }
    }
    policy = FakePolicy.new([result("only.xlsx"), result("done.xlsx")])
    pause = FakePause.new

    runner = HumanRuby::SegmentRunner.new(
      FakePlatform.new, out: StringIO.new, err: StringIO.new,
      reader: ->(path) { states.fetch(path) }, pause: pause, policy: policy
    )

    runner.run
    assert_equal [["only.xlsx", 0]], pause.seeded,
      "a workbook without the odometer falls back to base 0 rather than crashing"
  end
end
