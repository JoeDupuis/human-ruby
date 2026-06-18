require_relative "e2e/harness"
require "tempfile"
require "tmpdir"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "bytecode_parser"
require "spreadsheet_bridge"
require "pause_handler"

# End-to-end proof of the step-granular segment fence: compile a program with
# --segment-steps, then walk it through the REAL auto-executor one segment at a
# time — run to the fence, read the step odometer, re-base, re-seed, repeat —
# until the program finishes. Asserts the program still produces the correct
# output across many segments (execution + resume intact) AND that it actually
# segmented (the fence fired). Covers the three shapes the fence must size:
# straight-line (no frames), a call-free loop (loop-back bank), and recursion
# (SEND snapshot + _prep bank + RETURN bank).
#
# OPT-IN via E2E_RUN=1. Slow (~1s per executor tick). Run UNSANDBOXED in devenv.
class TestE2ESegment < Minitest::Test
  READER = File.expand_path("../lib/spreadsheet_reader.py", __dir__)
  MAX_SEGMENTS = 40

  def setup
    skip "set E2E_RUN=1 to run end-to-end executor tests" unless E2ERun.enabled?
  end

  def read_state(path)
    out, st = Open3.capture2("python3", READER, stdin_data: JSON.generate(path: path), err: File::NULL)
    raise "reader failed for #{path}" unless st.success?
    JSON.parse(out)
  end

  def run_one_segment(xlsx)
    Dir.mktmpdir("e2e-seg-") do |wd|
      args = [E2ERun::EXECUTOR, "--xlsx", xlsx, "--soffice", E2ERun.soffice,
              "--profile", E2ERun.worker_profile, "--workdir", wd, "--max-steps", "500"]
      out, err, st = Open3.capture3("python3", *args)
      raise "executor failed: #{err.lines.last}" unless st.success?
      JSON.parse(out[/\{.*\}/m] || out)
    end
  end

  # Walk `source` segment-by-segment at `segment_steps` budget; return the
  # collected stdout and the number of segments it took.
  def walk_segments(source, segment_steps)
    E2ERun.ensure_profile!
    pause = HumanRuby::PauseHandler.new
    seed = File.join(Dir.mktmpdir("e2e-seed-"), "seed.xlsx")
    Tempfile.create(["prog", ".rb"]) do |f|
      f.write(source)
      f.flush
      irep = BytecodeParser.new(f.path).parse
      SpreadsheetBridge.new(irep, output_path: seed, segment_steps: segment_steps).generate
    end

    segments = 0
    stdout = []
    loop do
      segments += 1
      flunk "exceeded #{MAX_SEGMENTS} segments — fence not advancing" if segments > MAX_SEGMENTS
      res = run_one_segment(seed)
      state = read_state(seed)
      stdout = state["stdout"] || []
      done = state["done"] || !(state["exit_code"].nil? || state["exit_code"].to_s.strip.empty?)
      break if done
      assert res["segment_reached"],
        "segment #{segments} neither finished nor hit the fence (stop=#{res["stop_reached"]})"
      r = pause.prepare_segment_seed(seed, state["step_total"])
      assert r.ok, "segment-seed write failed: #{r.error}"
    end
    [stdout.join("\n"), segments]
  end

  def assert_walk(source:, expected:, segment_steps:, min_segments: 2)
    got, segments = walk_segments(source, segment_steps)
    assert_equal expected, got, "wrong output after segmented walk (#{segments} segments)"
    assert_operator segments, :>=, min_segments,
      "expected the fence to split the run into >= #{min_segments} segments (got #{segments})"
  end

  def test_straight_line_segments_by_steps
    # No calls, no loops: the old frame fence could never cut this; the step
    # fence does (Live_notes alone advances the odometer).
    assert_walk(source: "a=1\nb=2\nc=3\nd=4\ne=5\nputs a+b+c+d+e\n",
                expected: "15", segment_steps: 6)
  end

  def test_call_free_loop_segments_by_steps
    # The loop-back bank lets a call-free loop count toward the fence.
    assert_walk(source: "i=0\nwhile i<5\n i=i+1\nend\nputs i\n",
                expected: "5", segment_steps: 8)
  end

  def test_recursion_segments_by_steps
    # SEND snapshot + _prep bank + RETURN bank keep the step count monotonic
    # across recursive calls, so deep recursion is sized (not under-counted).
    assert_walk(source: "def fact(n)\n if n<=1\n  1\n else\n  n*fact(n-1)\n end\nend\nputs fact(4)\n",
                expected: "24", segment_steps: 12)
  end

  # The user-facing `--auto --segment-steps N` path: the CLI drives the local
  # auto-executor through the segments and prints the program's output. This is
  # the "watch it segment, no humans/MTurk" way to try the feature.
  def test_cli_auto_segmented_walks_to_completion
    base = Dir.mktmpdir("e2e-cli-seg-")
    src = File.join(base, "loop.rb")
    File.write(src, "i=0\nwhile i<5\n i=i+1\nend\nputs i\n")
    xlsx = File.join(base, "loop.xlsx")
    bin = File.expand_path("../bin/human-ruby", __dir__)
    out, err, st = Open3.capture3(
      "ruby", bin, "run", src, "--auto", "--segment-steps", "8",
      "--verbose", "--no-open", "-o", xlsx
    )
    assert st.success?, "CLI failed: #{err}"
    assert_equal "5", out.strip, "program output after the segmented auto-walk"
    seg = err[/auto-walk finished — (\d+) segment/, 1].to_i
    assert_operator seg, :>, 1, "expected the run to split into multiple segments (#{err})"
  end
end
