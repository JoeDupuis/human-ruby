require_relative "mturk_platform"
require_relative "segment_runner"

module HumanRuby
  class MTurkRunner
    POLL_INTERVAL = 5

    def initialize(xlsx_path, graph:, mturk:,
                   title: "Run a Ruby program by hand — no coding (spreadsheet task)",
                   description: "Stand in for the computer and run a real Ruby program by hand, " \
                                "one step at a time in a spreadsheet. No coding, short how-to video, " \
                                "paid even if you get stuck.",
                   video_url: MTurkHit::VIDEO_URL, demo_url: MTurkHit::DEMO_URL,
                   estimated_minutes: MTurkHit::ESTIMATED_MINUTES,
                   reward: "0.05", assignment_duration: 3600, lifetime: 86_400,
                   folder: "human-ruby",
                   out: $stdout, err: $stderr, stdin: $stdin, verbose: false,
                   poll_interval: POLL_INTERVAL, max_segments: 100,
                   change_timeout: 120, read_retries: 3,
                   reader: nil, pause: nil, sleeper: nil)
      sleeper ||= ->(secs) { sleep secs }
      platform = MTurkPlatform.new(
        xlsx_path, graph: graph, mturk: mturk,
        title: title, description: description, video_url: video_url,
        demo_url: demo_url, estimated_minutes: estimated_minutes,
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
