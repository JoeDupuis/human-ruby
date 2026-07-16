require "test_helper"
require "executor_env"
require "open3"

# Full round-trip through the web stack with a simulated human: RunJob compiles
# the program, PoolPlatform provisions segments against a FakeGraph "cloud",
# and a worker thread claims each segment, walks the sheet with the LibreOffice
# auto-executor (the golden-master walker), and submits it — including a
# stdin park/resume in the middle.
#
# Slow (LibreOffice) and unsandboxed-only: gate behind WEB_E2E=1, run inside
# devenv shell.
class E2eRunTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  PROFILE_LABEL = "human-ruby-web-e2e-lo-profile".freeze
  DEADLINE = 300

  setup do
    skip "set WEB_E2E=1 (needs LibreOffice, unsandboxed devenv shell)" unless ENV["WEB_E2E"]
    @soffice = ExecutorEnv.find_soffice
    skip "LibreOffice not found" unless @soffice
    @profile = ExecutorEnv.ensure_profile(PROFILE_LABEL)
    @graph = FakeGraph.new(dir: Rails.root.join("tmp", "e2e_graph", SecureRandom.hex(4)).to_s)
    RunJob.graph_builder = -> { @graph }
    RunJob.poll_interval = 1
  end

  teardown do
    RunJob.graph_builder = nil
    RunJob.poll_interval = 5
    Run.destroy_all
  end

  test "a gets/puts program round-trips through pool claim, human execution and stdin" do
    run = Run.create!(
      name: "e2e round-trip",
      source: %(name = gets.chomp\nputs "hello " + name\n),
      visibility: "pool", segment_steps: 0, owner_id: "e2e-owner", status: "queued"
    )

    worker = start_worker(run)
    RunJob.perform_now(run)
    worker.join(DEADLINE)
    raise @worker_error if @worker_error

    run.reload
    assert_equal "succeeded", run.status, "run failed: #{run.error}"
    assert_equal 0, run.exit_code
    assert_includes run.terminal_events.where(kind: "stdout").pluck(:body), "hello Joe"

    assert_operator run.segments.count, :>=, 2, "stdin park should split the run into >= 2 segments"
    assert_equal [], run.segments.where.not(status: "settled").pluck(:status)
    assert run.stdin_lines.pending.none?
  end

  private

  # Plays the humans: claims every open segment, executes its sheet in
  # LibreOffice, submits it — and types into the terminal when the run parks
  # on stdin.
  def start_worker(run)
    Thread.new do
      answered = false
      deadline = Time.current + DEADLINE
      until run.reload.finished? || Time.current > deadline
        if (segment = Segment.uncached { run.segments.claimable.first })
          warn "e2e worker: claiming segment #{segment.position}"
          segment.claim_by("sim-human")
          execute_sheet(@graph.uploads.fetch(segment.item_id))
          # Mirror SegmentsController#complete, which only submits while the
          # task is still claimed: the live peek auto-submits the moment the
          # sheet reads as stopped, and the runner may have settled it while
          # we were still walking. A raw submit here would drag a settled
          # task back to "submitted" — something the real UI can't do.
          segment.reload
          segment.submit(outcome: "done") if segment.claimed?
          warn "e2e worker: submitted segment #{segment.position}"
        elsif run.waiting_stdin? && !answered
          warn "e2e worker: typing stdin"
          run.stdin_lines.create!(body: "Joe")
          answered = true
        else
          sleep 0.5
        end
      end
    rescue Exception => e
      @worker_error = e
      warn "e2e worker died: #{e.full_message}"
    end
  end

  def execute_sheet(xlsx)
    Dir.mktmpdir("web-e2e-walk-") do |wd|
      args = [
        ExecutorEnv::EXECUTOR_SCRIPT,
        "--xlsx", xlsx, "--soffice", @soffice,
        "--profile", @profile, "--workdir", wd,
        "--max-steps", "5000"
      ]
      _out, err, status = Open3.capture3("python3", *args)
      raise "auto executor failed: #{err.lines.last&.strip}" unless status.success?
    end
  end
end
