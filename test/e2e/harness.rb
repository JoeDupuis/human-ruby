require "json"
require "open3"
require "fileutils"
require "digest"
require "timeout"
require "minitest/autorun"

# Real end-to-end harness. For each test we spawn two processes:
#
#   * The CLI in run mode (`human-ruby run prog.rb -o xlsx --no-open`).
#     It generates the xlsx, then enters its watcher loop polling the file
#     for stdout updates and exiting when the CallStack empties (or when
#     the exit primitive's `Exit_code` cell is set). Its stdout is what a
#     real user sees in their terminal; its exit status is the program's
#     exit code.
#
#   * The dumb executor (lib/spreadsheet_executor.py) walking the same xlsx,
#     saving between actions. Each save triggers the CLI watcher to
#     re-read stdout and check for completion.
#
# After both finish we assert on the CLI's stdout and exit code (the
# user-visible contract) AND on the executor's view (catches divergence
# between what the spreadsheet stores and what the CLI surfaces).
#
# OPT-IN via E2E_RUN=1. Slow (~1s per executor tick from soffice).
# Must run UNSANDBOXED — soffice writes to its profile cache.
module E2ERun
  ROOT       = File.expand_path("../..", __dir__)
  BIN        = File.join(ROOT, "bin", "human-ruby")
  EXECUTOR   = File.join(ROOT, "lib", "spreadsheet_executor.py")
  WORK_DIR   = ENV["E2E_RUN_WORKDIR"] || File.join(ROOT, "tmp", "e2e_run")
  LO_PROFILE = ENV["E2E_RUN_PROFILE"] || File.join(ROOT, "tmp", ".lo_e2e_profile")
  TIMEOUT    = Integer(ENV["E2E_RUN_TIMEOUT"] || "600")
  CLI_GRACE  = Integer(ENV["E2E_RUN_CLI_GRACE"] || "60")

  module_function

  def enabled?
    ENV["E2E_RUN"] == "1" || ENV["E2E_RUN"] == "true"
  end

  def soffice
    @soffice ||= [
      "/opt/homebrew/bin/soffice",
      "/Applications/LibreOffice.app/Contents/MacOS/soffice",
      "soffice",
    ].find { |p| p == "soffice" || File.executable?(p) }
  end

  # Returns [stdout, stderr, status]. Keeping streams separate matters: the
  # executor's --trace logs go to stderr while the final result JSON is on
  # stdout. Merging them (capture2e) corrupts the JSON parse.
  #
  # Requires `python3 -c "import openpyxl"` to succeed — devenv.nix
  # provides this. Run tests inside `devenv shell`.
  def py_runner
    @py_runner ||= ->(args) { Open3.capture3("python3", *args) }
  end

  # One LO profile per (process, thread). Concurrent soffice on a shared
  # profile deadlocks on the profile lock — under hybrid fork+thread we
  # have multiple threads inside each forked child each running soffice.
  def worker_profile
    "#{LO_PROFILE}_p#{Process.pid}_t#{Thread.current.object_id}"
  end

  def ensure_profile!(profile = worker_profile)
    return if File.directory?(File.join(profile, "user"))
    FileUtils.mkdir_p(File.join(profile, "user"))
    File.write(File.join(profile, "user", "registrymodifications.xcu"), <<~XCU)
      <?xml version="1.0" encoding="UTF-8"?>
      <oor:items xmlns:oor="http://openoffice.org/2001/registry" xmlns:xs="http://www.w3.org/2001/XMLSchema" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
       <item oor:path="/org.openoffice.Office.Calc/Formula/Load"><prop oor:name="OOXMLRecalcMode" oor:op="fuse"><value>0</value></prop></item>
       <item oor:path="/org.openoffice.Office.Calc/Formula/Load"><prop oor:name="ODFRecalcMode" oor:op="fuse"><value>0</value></prop></item>
      </oor:items>
    XCU
  end

  # Compile + run a program end-to-end. Returns a result hash:
  #
  #   {
  #     "cli_stdout" => [...],   # what `human-ruby run` printed
  #     "cli_stderr" => [...],
  #     "cli_exit"   => Integer,
  #     "executor"   => { "stop_reached"=>..., "ticks"=>N, "stdout"=>[...], "trace"=>... }
  #   }
  def run(source:, inputs: [], stdin: nil, max_steps: 300, trace: false)
    ensure_profile!
    FileUtils.mkdir_p(WORK_DIR)
    tag  = Digest::SHA1.hexdigest([source, inputs, stdin, max_steps].inspect)[0, 12]
    base = File.join(WORK_DIR, tag)
    FileUtils.rm_rf(base)
    FileUtils.mkdir_p(base)

    src_rb = File.join(base, "prog.rb")
    File.write(src_rb, source)
    xlsx = File.join(base, "prog.xlsx")

    cli_args = ["ruby", BIN, "run", src_rb, "-o", xlsx, "--no-open"]
    cli_args.concat(["--inputs", inputs.join(",")]) unless inputs.empty?

    cli_out_r, cli_out_w = IO.pipe
    cli_err_r, cli_err_w = IO.pipe

    # When the test provides `stdin:`, pipe it to the CLI. The watcher
    # blocks on `$stdin.gets` only after the executor sets Exit_code =
    # "stdin", so the data sits buffered in the pipe until then; we
    # close our end immediately so a too-short stdin terminates the
    # CLI cleanly with EOF (gets returns nil-equivalent → exit 0).
    if stdin
      cli_in_r, cli_in_w = IO.pipe
      cli_pid = Process.spawn(*cli_args,
                              in: cli_in_r, out: cli_out_w, err: cli_err_w,
                              pgroup: true)
      cli_in_r.close
      cli_in_w.write(stdin)
      cli_in_w.close
    else
      cli_pid = Process.spawn(*cli_args,
                              in: :close, out: cli_out_w, err: cli_err_w,
                              pgroup: true)
    end

    cli_out_w.close
    cli_err_w.close

    cli_stdout_buf = +""
    cli_stderr_buf = +""
    out_thr = Thread.new { cli_stdout_buf << (cli_out_r.read || "") rescue nil }
    err_thr = Thread.new { cli_stderr_buf << (cli_err_r.read || "") rescue nil }

    begin
      # The CLI generates the xlsx synchronously before entering its watch
      # loop, but we don't get a "ready" signal — poll until the file
      # exists and a brief grace passes (so we don't read mid-save).
      Timeout.timeout(60) do
        until File.exist?(xlsx) && File.size(xlsx) > 0
          sleep 0.1
        end
      end
      sleep 0.3

      exec_result = run_executor(xlsx, base, max_steps, trace)

      # Executor done → CallStack empty (or Exit_code set). The CLI's
      # watcher polls every 0.5s; give it CLI_GRACE seconds to pick up
      # the final save and exit.
      Timeout.timeout(CLI_GRACE) { Process.wait(cli_pid) }
      cli_status = $?
    ensure
      # Any raise before the CLI exits (executor wedge, xlsx-poll or
      # CLI-grace timeout) must kill the CLI here: the pipe-pump joins
      # below never return while the CLI holds the pipe write ends, and
      # a raise path that skips the kill hangs the suite at teardown.
      if cli_status.nil?
        Process.kill("KILL", cli_pid) rescue nil
        Process.wait(cli_pid) rescue nil
      end
      out_thr.join
      err_thr.join
      cli_out_r.close rescue nil
      cli_err_r.close rescue nil
    end

    {
      "cli_stdout" => cli_stdout_buf.split("\n", -1).tap { |a| a.pop if a.last == "" },
      "cli_stderr" => cli_stderr_buf.split("\n", -1).tap { |a| a.pop if a.last == "" },
      "cli_exit"   => cli_status&.exitstatus,
      "executor"   => exec_result,
    }
  end

  def run_executor(xlsx, base, max_steps, trace)
    args = [
      EXECUTOR,
      "--xlsx", xlsx,
      "--soffice", soffice,
      "--profile", worker_profile,
      "--workdir", File.join(base, "recalc"),
      "--max-steps", max_steps.to_s,
    ]
    args << "--trace" if trace

    out = err = nil
    Timeout.timeout(TIMEOUT) do
      out, err, st = py_runner.call(args)
      raise "executor failed:\nSTDOUT:\n#{out}\nSTDERR:\n#{err}" unless st.success?
    end
    JSON.parse(out[/\{.*\}/m] || out)
  end
end

class E2ERunTest < Minitest::Test
  def setup
    skip "set E2E_RUN=1 to run end-to-end executor tests" unless E2ERun.enabled?
  end

  def run_program(source, **kw)
    E2ERun.run(source: source, **kw)
  end

  # Assert what a real user sees: CLI stdout + exit code. Also cross-check
  # that the executor's view of stdout matches (catches a watcher/executor
  # divergence). `expected_exit` defaults to 0. `stdin:` pipes a string
  # to the CLI's stdin — leave nil for programs that don't call `gets`.
  def assert_program(source:, stdout:, exit: 0, inputs: [], stdin: nil, **kw)
    result = run_program(source, inputs: inputs, stdin: stdin, **kw)
    expected_lines = Array(stdout).map(&:to_s)
    assert_equal expected_lines, result["cli_stdout"],
      "CLI stdout mismatch.\n  source: #{source.inspect}\n" \
      "  cli_stderr: #{result["cli_stderr"].inspect}\n" \
      "  executor stdout: #{result["executor"]["stdout"].inspect}"
    assert_equal expected_lines, result["executor"]["stdout"],
      "executor stdout mismatch (CLI saw #{result["cli_stdout"].inspect})"
    assert_equal exit, result["cli_exit"],
      "CLI exit code mismatch (stderr: #{result["cli_stderr"].inspect})"
    result
  end
end
