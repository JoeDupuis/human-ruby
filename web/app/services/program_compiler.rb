require "open3"

class ProgramCompiler
  class Error < StandardError; end

  COMPILE_SCRIPT = File.expand_path("../../bin/compile", __dir__)
  TIMEOUT = 120
  # Compiling runs on whatever source a visitor submits. mrbc and python inherit
  # these limits.
  LIMITS = HumanRuby::PythonScript.limits.merge(rlimit_cpu: TIMEOUT).freeze
  SLOTS = Concurrent::Semaphore.new(3)
  KEPT_ENV = %w[PATH TMPDIR LANG LC_ALL PYTHONPATH].freeze

  def initialize(run)
    @run = run
  end

  def compile
    dir = Rails.root.join("tmp", "runs", @run.token)
    FileUtils.mkdir_p(dir)
    source_path = dir.join("program.rb")
    xlsx_path = dir.join("program.xlsx")
    File.write(source_path, @run.source)

    SLOTS.acquire
    begin
      output = run_scrubbed(source_path.to_s, xlsx_path.to_s)
    ensure
      SLOTS.release
    end
    raise Error, "compile produced no workbook:\n#{output}" unless File.exist?(xlsx_path)

    xlsx_path.to_s
  end

  private

  # The submitted program is untrusted. mrbc only compiles it (never executes),
  # but run the whole compile phase in a subprocess with a scrubbed env anyway
  # so a parser exploit finds no credentials to read.
  def run_scrubbed(source_path, xlsx_path)
    env = KEPT_ENV.filter_map { |k| [k, ENV[k]] if ENV[k] }.to_h
    Open3.popen2e(
      env, RbConfig.ruby, COMPILE_SCRIPT, source_path, xlsx_path, @run.segment_steps.to_s,
      unsetenv_others: true, chdir: File.dirname(source_path), pgroup: true, **LIMITS
    ) do |stdin, out, wait_thr|
      stdin.close
      reader = Thread.new { out.read }
      unless wait_thr.join(TIMEOUT)
        Process.kill("KILL", -wait_thr.pid) rescue nil
        reader.join(5)
        raise Error, "compile timed out after #{TIMEOUT}s"
      end
      output = reader.value
      raise Error, "compile failed:\n#{output}" unless wait_thr.value.success?

      output
    end
  end
end
