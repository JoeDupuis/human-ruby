class TerminalWriter
  # dedup: for the runner's stdout stream, which replays the sheet's cumulative
  # stdout list — skip lines the live mid-segment peek already emitted. The Nth
  # line pushed through this writer is the sheet's Nth stdout line, so it's
  # already in the terminal iff the terminal holds >= N stdout events.
  def initialize(run, kind: "stdout", dedup: false)
    @run = run
    @kind = kind
    @dedup = dedup
    @pushed = 0
  end

  def puts(*lines)
    lines = [""] if lines.empty?
    lines.flatten.each do |line|
      line.to_s.split("\n", -1).each { |part| emit(part) }
    end
    nil
  end

  def print(str) = puts(str)
  def write(str) = puts(str)
  def flush = nil

  private

  def emit(body)
    if @dedup
      @pushed += 1
      return if @pushed <= @run.terminal_events.where(kind: @kind).count
    end
    @run.terminal_events.create!(kind: @kind, body: body)
  end
end
