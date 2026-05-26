require "json"
require "open3"
require "fileutils"
require "digest"
require "timeout"
require "minitest/autorun"

# Real end-to-end harness: compile a Ruby program with the CLI, then drive
# the generated workbook through the dumb executor (test/e2e/executor.py).
# The executor recalcs via soffice between every substep, reads CF colors
# and resolved values from the HTML export, and applies the canonical
# action for each substep type (blue write / green sync / red delete /
# purple skip / yellow forward-jump).
#
# These tests are OPT-IN (set E2E_RUN=1) and slow: every recalc spends
# ~0.7-1.5s on a soffice cold start. A 10-substep program is ~10s.
# Must run UNSANDBOXED — the sandbox blocks soffice's profile/cache writes.
module E2ERun
  ROOT       = File.expand_path("../..", __dir__)
  BIN        = File.join(ROOT, "bin", "human-ruby")
  EXECUTOR   = File.join(__dir__, "executor.py")
  WORK_DIR   = ENV["E2E_RUN_WORKDIR"] || File.join(ROOT, "tmp", "e2e_run")
  LO_PROFILE = ENV["E2E_RUN_PROFILE"] || File.join(ROOT, "tmp", ".lo_e2e_profile")
  TIMEOUT    = Integer(ENV["E2E_RUN_TIMEOUT"] || "600")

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

  # openpyxl's not in the system python on macOS — mirror SpreadsheetBridge's
  # nix-shell fallback once per process.
  # Returns [stdout, stderr, status]. Keeping streams separate matters: the
  # executor's --trace logs go to stderr while the final result JSON is on
  # stdout. Merging them (capture2e) corrupts the JSON parse.
  def py_runner
    @py_runner ||= begin
      _, st = Open3.capture2e("python3", "-c", "import openpyxl")
      if st.success?
        ->(args) { Open3.capture3("python3", *args) }
      else
        lambda do |args|
          quoted = (["python3", *args].map { |a| "'#{a.gsub("'", "'\\''")}'" }).join(" ")
          Open3.capture3("nix-shell", "-p", "python3Packages.openpyxl", "--run", quoted)
        end
      end
    end
  end

  def ensure_profile!
    return if File.directory?(File.join(LO_PROFILE, "user"))
    FileUtils.mkdir_p(File.join(LO_PROFILE, "user"))
    File.write(File.join(LO_PROFILE, "user", "registrymodifications.xcu"), <<~XCU)
      <?xml version="1.0" encoding="UTF-8"?>
      <oor:items xmlns:oor="http://openoffice.org/2001/registry" xmlns:xs="http://www.w3.org/2001/XMLSchema" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
       <item oor:path="/org.openoffice.Office.Calc/Formula/Load"><prop oor:name="OOXMLRecalcMode" oor:op="fuse"><value>0</value></prop></item>
       <item oor:path="/org.openoffice.Office.Calc/Formula/Load"><prop oor:name="ODFRecalcMode" oor:op="fuse"><value>0</value></prop></item>
      </oor:items>
    XCU
  end

  # Compile `source` (Ruby string), then drive the resulting workbook
  # through the dumb executor. Returns the parsed JSON result hash:
  #   { "stop_reached" => bool, "ticks" => N, "stdout" => [...], "trace" => [...] }
  def run(source:, max_steps: 300, trace: false, compile_flags: [])
    ensure_profile!
    FileUtils.mkdir_p(WORK_DIR)
    tag  = Digest::SHA1.hexdigest([source, compile_flags, max_steps].inspect)[0, 12]
    base = File.join(WORK_DIR, tag)
    FileUtils.rm_rf(base)
    FileUtils.mkdir_p(base)

    src_rb = File.join(base, "prog.rb")
    File.write(src_rb, source)
    xlsx = File.join(base, "prog.xlsx")
    out, st = Open3.capture2e("ruby", BIN, "compile", src_rb, "-o", xlsx, *compile_flags)
    raise "CLI compile failed:\n#{out}" unless st.success? && File.exist?(xlsx)

    args = [
      EXECUTOR,
      "--xlsx", xlsx,
      "--soffice", soffice,
      "--profile", LO_PROFILE,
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

  # Assert that the program's full stdout matches the expected lines.
  def assert_stdout(expected_lines, source:, **kw)
    result = run_program(source, **kw)
    got = result["stdout"]
    assert_equal Array(expected_lines).map(&:to_s), got,
      "stdout mismatch.\n  source: #{source.inspect}\n  trace: " \
      "#{result["trace"].inspect rescue "(disabled)"}"
  end
end
