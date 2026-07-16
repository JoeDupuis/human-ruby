class RunJob < ApplicationJob
  class GraphNotAuthenticated < StandardError; end

  queue_as :runs

  class_attribute :graph_builder, default: nil
  class_attribute :poll_interval, default: 5

  def perform(run)
    run.update!(status: "compiling")
    seed_path = ProgramCompiler.new(run).compile

    run.update!(status: "running")
    exit_code = build_runner(run, seed_path).run
    run.update!(status: "succeeded", exit_code: exit_code || 0)
  rescue ProgramCompiler::Error, GraphNotAuthenticated => e
    fail_run(run, e.message)
  rescue StandardError => e
    fail_run(run, "#{e.class}: #{e.message}")
  end

  private

  def build_runner(run, seed_path)
    system_out = TerminalWriter.new(run, kind: "system")
    HumanRuby::SegmentRunner.new(
      PoolPlatform.new(run, graph: build_graph, err: system_out, poll_interval: poll_interval,
                            stdout_sync: StdoutSync.new(run), sleeper: pool_friendly_sleeper,
                            stop_check: ->(path) { SheetPeek.stopped?(path, segment_steps: run.segment_steps) }),
      out: TerminalWriter.new(run, dedup: true),
      err: system_out,
      stdin: StdinQueue.new(run, sleeper: pool_friendly_sleeper),
      sleeper: pool_friendly_sleeper,
      verbose: false,
      poll_interval: poll_interval,
      segment_steps: run.segment_steps,
      canonical_seed: seed_path,
      trace: HumanRuby::TraceStore.new(run.token, dir: Rails.root.join("tmp", "traces").to_s)
    )
  end

  # These jobs live as long as the run (hours). Return the thread's DB
  # connection to the pool before every sleep so idle runs don't starve web
  # requests.
  def pool_friendly_sleeper
    lambda do |secs|
      ActiveRecord::Base.connection_pool.release_connection
      sleep secs
    end
  end

  def build_graph
    return graph_builder.call if graph_builder

    graph = HumanRuby::GraphClient.new(interactive: false)
    unless graph.authenticated?
      raise GraphNotAuthenticated,
            "OneDrive is not authenticated — run `bin/rails graph:auth` once on the server"
    end
    graph.authenticate!
    graph
  end

  def fail_run(run, message)
    run.terminal_events.create!(kind: "system", body: message)
    run.update!(status: "failed", error: message)
  end
end
