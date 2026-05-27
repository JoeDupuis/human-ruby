require "fileutils"
require "tmpdir"
require_relative "spreadsheet_watcher"

# Drives a generated workbook to completion without a human in the loop.
#
# Spawns the dumb spreadsheet executor (lib/spreadsheet_executor.py — the
# same script the e2e test harness uses) against the xlsx the CLI just
# generated. The executor walks the substeps (recalc -> read CF colours
# -> apply action -> save), and the existing SpreadsheetWatcher polls the
# same file to stream stdout to the terminal and report the program's
# exit code -- so `--auto` behaves like a normal `ruby` run.
class AutoRunner
  EXECUTOR_SCRIPT = File.expand_path("spreadsheet_executor.py", __dir__)
  SOFFICE_CANDIDATES = [
    "/opt/homebrew/bin/soffice",
    "/Applications/LibreOffice.app/Contents/MacOS/soffice",
    "/usr/bin/soffice",
    "/usr/local/bin/soffice",
  ].freeze
  EXECUTOR_FLUSH_GRACE = 5

  def initialize(xlsx_path, out: $stdout, err: $stderr, verbose: false,
                 max_steps: nil, trace: false)
    @xlsx_path = xlsx_path
    @out = out
    @err = err
    @verbose = verbose
    @max_steps = max_steps
    @trace = trace
  end

  def run
    soffice = find_soffice
    abort "human-ruby --auto: LibreOffice (soffice) not found in PATH or common locations" unless soffice

    profile = ensure_profile
    workdir = Dir.mktmpdir("human-ruby-auto-")

    executor_pid = nil
    watcher_thread = nil
    exit_code = nil

    begin
      executor_pid = spawn_executor(soffice, profile, workdir)
      @err.puts "human-ruby --auto: executor pid=#{executor_pid}" if @verbose

      watcher = SpreadsheetWatcher.new(@xlsx_path, out: @out, err: @err,
                                       reopen_on_stdin: false)
      watcher_thread = Thread.new { exit_code = watcher.watch }

      _, status = Process.wait2(executor_pid)
      executor_pid = nil

      unless status.success?
        @err.puts "human-ruby --auto: executor exited with status #{status.exitstatus}"
        return status.exitstatus || 1
      end

      # Executor walked to DONE. The watcher polls every 0.5s and needs
      # one more cycle to read the final saved state. Give it a short
      # grace period; if it still hasn't returned we force it out and
      # fall back to exit_code 0 (executor succeeded means the program
      # ran to completion).
      waited = 0.0
      while watcher_thread.alive? && waited < EXECUTOR_FLUSH_GRACE
        sleep 0.2
        waited += 0.2
      end

      if watcher_thread.alive?
        @err.puts "human-ruby --auto: watcher did not pick up final state after #{EXECUTOR_FLUSH_GRACE}s; assuming exit 0"
        watcher_thread.kill
        return 0
      end

      exit_code || 0
    ensure
      if executor_pid
        Process.kill("TERM", executor_pid) rescue nil
        Process.wait(executor_pid) rescue nil
      end
      watcher_thread&.kill if watcher_thread&.alive?
      FileUtils.rm_rf(workdir) if workdir && Dir.exist?(workdir)
    end
  end

  private

  def find_soffice
    SOFFICE_CANDIDATES.find { |p| File.executable?(p) } || which("soffice")
  end

  def which(name)
    ENV["PATH"].to_s.split(File::PATH_SEPARATOR).each do |dir|
      path = File.join(dir, name)
      return path if File.executable?(path)
    end
    nil
  end

  # Mirror the e2e harness's recalc-on-load profile so soffice picks up
  # every formula change without us having to script Calc directly.
  def ensure_profile
    profile = File.join(Dir.tmpdir, "human-ruby-auto-lo-profile")
    user_dir = File.join(profile, "user")
    return profile if File.directory?(user_dir)

    FileUtils.mkdir_p(user_dir)
    File.write(File.join(user_dir, "registrymodifications.xcu"), <<~XCU)
      <?xml version="1.0" encoding="UTF-8"?>
      <oor:items xmlns:oor="http://openoffice.org/2001/registry" xmlns:xs="http://www.w3.org/2001/XMLSchema" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
       <item oor:path="/org.openoffice.Office.Calc/Formula/Load"><prop oor:name="OOXMLRecalcMode" oor:op="fuse"><value>0</value></prop></item>
       <item oor:path="/org.openoffice.Office.Calc/Formula/Load"><prop oor:name="ODFRecalcMode" oor:op="fuse"><value>0</value></prop></item>
      </oor:items>
    XCU
    profile
  end

  def spawn_executor(soffice, profile, workdir)
    args = [
      EXECUTOR_SCRIPT,
      "--xlsx", @xlsx_path,
      "--soffice", soffice,
      "--profile", profile,
      "--workdir", workdir,
    ]
    args.push("--max-steps", @max_steps.to_s) if @max_steps
    args << "--trace" if @trace

    # Surface executor stderr to ours whenever the user has asked for any
    # diagnostic output (verbose or trace) — otherwise the trace JSON would
    # be silently dropped, which is the opposite of what `--auto-trace` is
    # for. Routine ticks stay quiet by default.
    spawn_opts = {
      in: :close,
      out: File::NULL,
      err: (@verbose || @trace) ? @err : File::NULL,
      pgroup: true,
    }

    # Match the watcher's python-discovery fallback (system python first,
    # then nix-shell with openpyxl) so users on either setup just work.
    if system_python_has_openpyxl?
      Process.spawn("python3", *args, **spawn_opts)
    else
      quoted = (["python3", *args].map { |a| "'#{a.gsub("'", "'\\''")}'" }).join(" ")
      Process.spawn("nix-shell", "-p", "python3Packages.openpyxl",
                    "--run", quoted, **spawn_opts)
    end
  end

  def system_python_has_openpyxl?
    return @system_python_has_openpyxl unless @system_python_has_openpyxl.nil?
    require "open3"
    _, st = Open3.capture2e("python3", "-c", "import openpyxl")
    @system_python_has_openpyxl = st.success?
  end
end
