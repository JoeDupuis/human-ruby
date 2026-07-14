class StdinQueue
  def initialize(run, poll_interval: 1, sleeper: nil)
    @run = run
    @poll_interval = poll_interval
    @sleeper = sleeper || ->(secs) { sleep secs }
  end

  def gets
    @run.update!(status: "waiting_stdin")
    loop do
      # Runs inside a long-lived job: the input row is inserted by a web
      # request thread, which never invalidates this thread's query cache —
      # a cached read here spins forever on "no input yet".
      line = StdinLine.uncached { @run.stdin_lines.pending.first }
      if line
        line.update!(consumed_at: Time.current)
        @run.update!(status: "running")
        return line.eof? ? nil : "#{line.body}\n"
      end
      @sleeper.call(@poll_interval)
    end
  end
end
