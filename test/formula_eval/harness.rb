require "json"
require "open3"
require "fileutils"
require "digest"
require "timeout"
require "minitest/autorun"

# Value- and color-level regression harness for the generated spreadsheet's
# dynamic formulas.
#
#   generate (real Ruby -> xlsx via the CLI)
#     -> simulate a user filling cells (openpyxl)
#       -> LibreOffice headless recalc (forced recalc-on-load profile)
#         -> read back computed values (openpyxl data_only)
#         -> read back resolved conditional-format colors (HTML export)
#
# These tests are deliberately slow (LibreOffice cold start + recalc). They
# are OPT-IN: set FORMULA_EVAL=1 to run them, otherwise every case skips.
# They must run UNSANDBOXED — the sandbox silently blocks LibreOffice's
# profile/cache writes (same constraint as test_cli's PTY note in CLAUDE.md).
module FormulaEval
  ROOT       = File.expand_path("../..", __dir__)
  BIN        = File.join(ROOT, "bin", "human-ruby")
  PY_TOOL    = File.join(__dir__, "recalc.py")
  # Overridable so parallel runners don't share a LibreOffice profile
  # (concurrent soffice on one profile dir deadlocks on the profile lock).
  WORK_DIR   = ENV["FORMULA_EVAL_WORKDIR"] || File.join(ROOT, "tmp", "formula_eval")
  LO_PROFILE = ENV["FORMULA_EVAL_PROFILE"] || File.join(ROOT, "tmp", ".lo_formula_profile")

  CMD_TIMEOUT = Integer(ENV["FORMULA_EVAL_TIMEOUT"] || "150")

  # Excel "standard" theme fills the generator uses, mapped to readable names.
  COLORS = {
    "#FFC7CE" => :red,      # bad / error / NOT IN SYNC
    "#C6EFCE" => :green,    # good / IN SYNC
    "#B7E3CE" => :green,    # good (generator variant)
    "#E2DAF0" => :skip,     # idempotent-skip purple
    "#FFD700" => :yellow,   # editable
    "#D9D9D9" => :gray,     # non-editable / formula-driven
  }.freeze

  module_function

  def enabled?
    ENV["FORMULA_EVAL"] == "1" || ENV["FORMULA_EVAL"] == "true"
  end

  def soffice
    @soffice ||= [
      "/opt/homebrew/bin/soffice",
      "/Applications/LibreOffice.app/Contents/MacOS/soffice",
      "soffice",
    ].find { |p| p == "soffice" || File.executable?(p) }
  end

  def run!(*cmd, label:, timeout: CMD_TIMEOUT, kill_match: nil)
    r, w = IO.pipe
    pid = Process.spawn(*cmd, in: :close, out: w, err: w, pgroup: true)
    w.close
    out = +""
    pump = Thread.new { out << r.read rescue nil }
    begin
      Timeout.timeout(timeout) { Process.wait(pid) }
      status = $?
    rescue Timeout::Error
      pgid = (Process.getpgid(pid) rescue pid)
      Process.kill("-KILL", pgid) rescue nil
      Process.kill("KILL", pid) rescue nil
      (Process.wait(pid) rescue nil)
      system("pkill", "-9", "-f", kill_match) if kill_match
      pump.kill
      r.close rescue nil
      raise "FORMULA-EVAL TIMEOUT: #{label} exceeded #{timeout}s and was " \
            "killed (likely a circular reference or a concurrent-soffice " \
            "deadlock). Set FORMULA_EVAL_TIMEOUT to change the cap.\n" \
            "Partial output:\n#{out[0, 2000]}"
    end
    pump.join
    r.close rescue nil
    [out, status]
  end

  def run_stdin!(*cmd, stdin:, label:, timeout: CMD_TIMEOUT, kill_match: nil)
    rin, win = IO.pipe
    rout, wout = IO.pipe
    pid = Process.spawn(*cmd, in: rin, out: wout, err: wout, pgroup: true)
    rin.close
    wout.close
    writer = Thread.new { win.write(stdin) rescue nil; win.close rescue nil }
    out = +""
    pump = Thread.new { out << rout.read rescue nil }
    begin
      Timeout.timeout(timeout) { Process.wait(pid) }
      status = $?
    rescue Timeout::Error
      pgid = (Process.getpgid(pid) rescue pid)
      Process.kill("-KILL", pgid) rescue nil
      Process.kill("KILL", pid) rescue nil
      (Process.wait(pid) rescue nil)
      system("pkill", "-9", "-f", kill_match) if kill_match
      writer.kill
      pump.kill
      raise "FORMULA-EVAL TIMEOUT: #{label} exceeded #{timeout}s and was " \
            "killed (likely a circular reference or a concurrent-soffice " \
            "deadlock). Set FORMULA_EVAL_TIMEOUT to change the cap.\n" \
            "Partial output:\n#{out[0, 2000]}"
    end
    writer.join
    pump.join
    rout.close rescue nil
    [out, status]
  end

  # Requires `python3 -c "import openpyxl"` to succeed — devenv.nix
  # provides this. Run tests inside `devenv shell` (or `direnv` if you
  # have devenv auto-loading), never against bare system python3.
  def py_runner
    @py_runner ||= ->(args, stdin) {
      run_stdin!("python3", *args, stdin: stdin, label: "python3 #{args[1]}")
    }
  end

  def python(subcmd, *file_args, stdin:)
    out, st = py_runner.call([PY_TOOL, subcmd, *file_args], stdin)
    raise "recalc.py #{subcmd} failed:\n#{out}" unless st.success?
    JSON.parse(out[/\{.*\}/m] || out)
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

  def soffice_convert(src, to, outdir)
    profile = worker_profile
    ensure_profile!(profile)
    FileUtils.mkdir_p(outdir)
    out, st = run!(
      soffice, "--headless", "--norestore", "--nologo",
      "-env:UserInstallation=file://#{profile}",
      "--convert-to", to, "--outdir", outdir, src,
      label: "soffice --convert-to #{to}", kill_match: profile
    )
    produced = File.join(outdir, "#{File.basename(src, '.*')}.#{to.split(':').first}")
    raise "soffice --convert-to #{to} failed:\n#{out}" unless st.success? && File.exist?(produced)
    produced
  end

  # Compile `source` (Ruby string), apply `writes` (a hash of ref => value
  # simulating user input), recalc, and return computed `values` and resolved
  # `colors`. Refs are defined names ("Editable_R1") or "Sheet!A1".
  def evaluate(source:, writes: {}, values: [], colors: [], locate: {}, compile_flags: [])
    FileUtils.mkdir_p(WORK_DIR)
    tag  = Digest::SHA1.hexdigest([source, writes, locate, compile_flags].inspect)[0, 12]
    # Suffix the base with worker identity. Tests that share source/writes
    # (e.g., the HELPER_SRC suite in test_formula_objectheap.rb, where only
    # `values:`/`colors:` differ) would otherwise collide under hybrid
    # fork+thread parallelism — one thread's `rm_rf(base)` wipes another's
    # `filled.xlsx` mid-evaluate.
    worker = "p#{Process.pid}_t#{Thread.current.object_id}"
    base = File.join(WORK_DIR, "#{tag}_#{worker}")
    FileUtils.rm_rf(base)
    FileUtils.mkdir_p(base)

    src_rb = File.join(base, "prog.rb")
    File.write(src_rb, source)
    gen = File.join(base, "gen.xlsx")
    out, st = run!("ruby", BIN, "compile", src_rb, "-o", gen, *compile_flags,
                   label: "ruby bin/human-ruby compile")
    raise "CLI compile failed:\n#{out}" unless st.success? && File.exist?(gen)

    # Resolve formula-text locators against the pre-recalc workbook, then
    # rewrite any value/color ref that names a locator to its coordinate.
    resolved = {}
    unless locate.empty?
      specs = locate.map { |name, s| { name: name.to_s, **s } }
      resolved = python("locate", gen, stdin: JSON.generate(specs))["located"]
    end
    values = values.map { |r| resolved[r.to_s] || r }
    colors = colors.map { |r| resolved[r.to_s] || r }

    filled = File.join(base, "filled.xlsx")
    python("fill", gen, filled, stdin: JSON.generate(writes))

    rekey = ->(h) { h.transform_keys { |k| resolved.key(k) || k } }

    recalced = soffice_convert(filled, "xlsx", File.join(base, "recalc"))
    result = { values: {}, colors: {} }
    unless values.empty?
      result[:values] = rekey.call(python("values", recalced, stdin: JSON.generate(values))["values"])
    end

    unless colors.empty?
      html = soffice_convert(recalced, "html", File.join(base, "html"))
      raw = rekey.call(python("colors", html, stdin: JSON.generate(colors))["colors"])
      result[:colors] = raw.transform_values do |info|
        next nil if info.nil?
        info.merge("name" => COLORS[(info["bg"] || "").upcase])
      end
    end
    result
  end
end

class FormulaEvalTest < Minitest::Test
  def setup
    skip "set FORMULA_EVAL=1 to run formula-eval tests" unless FormulaEval.enabled?
  end

  def evaluate(**kw)
    FormulaEval.evaluate(**kw)
  end

  # Assert a formula's recalculated value.
  def assert_value(expected, source:, writes: {}, ref:, **kw)
    got = evaluate(source: source, writes: writes, values: [ref], **kw)[:values][ref.to_s]
    assert_equal expected, got, "#{ref} recalculated to #{got.inspect}, expected #{expected.inspect}"
  end

  # Assert the resolved conditional-format fill bucket (:red/:green/:skip/...).
  def assert_fill(expected_name, source:, writes: {}, ref:, **kw)
    info = evaluate(source: source, writes: writes, colors: [ref], **kw)[:colors][ref.to_s]
    refute_nil info, "no cell rendered for #{ref}"
    assert_equal expected_name, info["name"],
      "#{ref} fill was #{info["bg"].inspect} (#{info["name"].inspect}), expected #{expected_name.inspect}"
  end
end
