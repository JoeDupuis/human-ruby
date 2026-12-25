require "json"
require "open3"

module HumanRuby
  # Runs one of the lib/*.py helpers with a JSON payload on stdin.
  #
  # The workbooks these helpers open come back from anonymous editors, so a
  # sheet can be crafted to need unbounded memory (a named range covering
  # millions of cells is enough). The caps make such a sheet fail like any other
  # unreadable one instead of taking the server down. macOS doesn't enforce
  # RLIMIT_AS, so only Linux sets it.
  module PythonScript
    CPU_SECONDS = 60
    MEMORY_BYTES = 2 * 1024**3

    def self.limits
      return { rlimit_cpu: CPU_SECONDS } unless RUBY_PLATFORM.include?("linux")

      { rlimit_cpu: CPU_SECONDS, rlimit_as: MEMORY_BYTES }
    end

    # => [stdout, Process::Status]
    def self.run(script, payload)
      Open3.capture2("python3", script, stdin_data: JSON.generate(payload), err: File::NULL, **limits)
    end
  end
end
