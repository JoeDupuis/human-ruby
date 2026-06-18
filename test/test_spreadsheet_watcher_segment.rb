require "minitest/autorun"
require "stringio"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "spreadsheet_watcher"

# The watcher's fixed-size-segment branch: when the step odometer crosses the
# budget (program unfinished, no pause sentinel), re-base the sheet in place
# (via the pause handler) and keep going — same session, and SILENT in
# non-verbose so plain `run` reads like `ruby`. The Done page stays a plain
# dead-end (no off-taxonomy step); the worker just closes. Driven here with
# injected store/reader/pause so it's fast and deterministic.
class TestSpreadsheetWatcherSegment < Minitest::Test
  class FakeStore
    attr_reader :commits
    def initialize; @v = 0; @commits = 0; end
    def path; "seg.xlsx"; end
    def version; @v += 1; end   # always changes → every tick reads
    def refresh; end
    def commit; @commits += 1; end
  end

  class FakePause
    attr_reader :seeded
    def initialize; @seeded = []; end
    def prepare_segment_seed(path, base)
      @seeded << [path, base]
      HumanRuby::PauseHandler::Result.new(ok: true, error: nil)
    end
  end

  def watcher(states, pause, out: StringIO.new)
    queue = states.dup
    SpreadsheetWatcher.new(
      store: FakeStore.new, out: out, err: StringIO.new, stdin: StringIO.new,
      segment_steps: 8, poll_interval: 0,
      pause: pause, reader: ->(_path) { queue.shift }
    )
  end

  def test_fence_rebases_in_place_then_continues_to_done
    pause = FakePause.new
    out = StringIO.new
    states = [
      { "ok" => true, "done" => false, "exit_code" => nil, "stdout" => [],
        "step_total" => 8, "step_base" => 0 },                 # fence: 8 - 0 >= 8
      { "ok" => true, "done" => true, "exit_code" => nil, "stdout" => ["5"] },
    ]
    code = watcher(states, pause, out: out).watch

    assert_equal 0, code
    assert_equal [["seg.xlsx", 8]], pause.seeded,
      "the fence must re-base Step_base to the submitted step odometer, in place"
    assert_equal "5\n", out.string,
      "non-verbose output is just the program's stdout — no segment chatter"
  end

  def test_below_budget_does_not_rebase
    pause = FakePause.new
    states = [
      { "ok" => true, "done" => false, "exit_code" => nil, "stdout" => [],
        "step_total" => 4, "step_base" => 0 },                 # 4 - 0 < 8 → not a fence
      { "ok" => true, "done" => true, "exit_code" => nil, "stdout" => [] },
    ]
    watcher(states, pause).watch
    assert_empty pause.seeded, "below the segment size the watcher must not re-base"
  end
end
