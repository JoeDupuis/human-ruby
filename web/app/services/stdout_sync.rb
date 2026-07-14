# Emits the sheet's cumulative stdout list into the run's terminal, appending
# only lines the terminal doesn't have yet. Both the mid-segment live peek and
# the runner's harvest-time stream feed the same cumulative sequence, so a
# count cursor is an exact dedup.
class StdoutSync
  def initialize(run)
    @run = run
  end

  def sync(lines)
    existing = @run.terminal_events.where(kind: "stdout").count
    lines.drop(existing).each do |line|
      @run.terminal_events.create!(kind: "stdout", body: line.to_s)
    end
  end
end
