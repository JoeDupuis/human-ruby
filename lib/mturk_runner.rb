require_relative "mturk_platform"
require_relative "segment_runner"

module HumanRuby
  class MTurkRunner
    POLL_INTERVAL = 5

    def initialize(xlsx_path, graph:, mturk:,
                   title: "Run one step of a Ruby program by hand",
                   description: "Follow the spreadsheet's instructions step by step.",
                   instructions: "You'll execute part of a Ruby program by filling in a spreadsheet.",
                   reward: "0.05", assignment_duration: 3600, lifetime: 86_400,
                   folder: "human-ruby",
                   out: $stdout, err: $stderr, stdin: $stdin, verbose: false,
                   poll_interval: POLL_INTERVAL, max_segments: 100,
                   change_timeout: 120, read_retries: 3,
                   reader: nil, pause: nil, sleeper: nil)
      sleeper ||= ->(secs) { sleep secs }
      platform = MTurkPlatform.new(
        xlsx_path, graph: graph, mturk: mturk,
        title: title, description: description, instructions: instructions,
        reward: reward, assignment_duration: assignment_duration, lifetime: lifetime,
        folder: folder, err: err, verbose: verbose,
        poll_interval: poll_interval, change_timeout: change_timeout, sleeper: sleeper
      )
      @runner = SegmentRunner.new(
        platform,
        out: out, err: err, stdin: stdin, verbose: verbose,
        max_segments: max_segments, read_retries: read_retries,
        reader: reader, pause: pause, sleeper: sleeper, poll_interval: poll_interval
      )
    end

    def run
      @runner.run
    end
  end
end
