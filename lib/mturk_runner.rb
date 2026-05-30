require "json"
require "open3"
require "securerandom"
require_relative "sheet_store"
require_relative "pause_handler"
require_relative "mturk_hit"
require_relative "vm_sentinels"

module HumanRuby
  class MTurkRunner
    include VmSentinels

    READER_SCRIPT = File.join(File.expand_path("..", __FILE__), "spreadsheet_reader.py")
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
      @xlsx_path = xlsx_path
      @graph = graph
      @mturk = mturk
      @title = title
      @description = description
      @instructions = instructions
      @reward = reward
      @assignment_duration = assignment_duration
      @lifetime = lifetime
      @folder = folder
      @out = out
      @err = err
      @verbose = verbose
      @stdin_io = stdin
      @poll_interval = poll_interval
      @max_segments = max_segments
      @change_timeout = change_timeout
      @read_retries = read_retries
      @reader = reader || method(:default_read_state)
      @pause = pause || PauseHandler.new
      @sleeper = sleeper || ->(secs) { sleep secs }
    end

    def run
      @item_id = @graph.upload(@xlsx_path, remote_name, folder: @folder)
      store = OneDriveStore.new(@graph, @item_id)
      printed = 0
      segment = 0

      loop do
        segment += 1
        raise "human-ruby: gave up after #{@max_segments} segments without the program finishing" if segment > @max_segments

        baseline = safe_content_tag
        link = @graph.create_link(@item_id)
        @open_permission = link[:permission_id]
        @open_hit = post_hit(link[:url])
        @err.puts "human-ruby: segment #{segment} posted as HIT #{@open_hit} -> #{link[:url]}" if @verbose

        assignment = await_submission(@open_hit)

        @graph.revoke(@item_id, @open_permission)
        @open_permission = nil
        approve(assignment)
        @open_hit = nil

        state = read_after_change(store, baseline)
        printed = stream_stdout(state, printed)

        case state["exit_code"].to_s
        when STDIN_REQUEST
          return 0 if handle_stdin(store) == :eof
        when EXTENSION_REQUEST
          handle_extension(state, store)
        else
          return exit_code_for(state["exit_code"]) if state["done"] || state["exit_code"]
        end
      end
    ensure
      teardown
    end

    private

    def post_hit(url)
      question = MTurkHit.question(edit_url: url, title: @title, instructions: @instructions)
      @mturk.create_hit(
        question: question, title: @title, description: @description,
        reward: @reward, assignment_duration: @assignment_duration, lifetime: @lifetime
      )
    end

    def await_submission(hit_id)
      max_polls = [(@lifetime.to_f / @poll_interval).ceil, 1].max
      max_polls.times do
        assignment = @mturk.submitted_assignment(hit_id)
        return assignment if assignment
        @sleeper.call(@poll_interval)
      end
      raise "human-ruby: HIT #{hit_id} expired after ~#{@lifetime}s with no submission"
    end

    def approve(assignment)
      return unless assignment
      @mturk.approve(assignment.assignment_id)
    rescue StandardError => e
      @err.puts "human-ruby: warning: could not approve assignment #{assignment.assignment_id} (#{e.message})"
    end

    def read_after_change(store, baseline)
      wait_for_change(baseline)
      @read_retries.times do
        store.refresh
        state = @reader.call(store.path)
        return state if state["ok"]
        @sleeper.call(@poll_interval)
      end
      raise "human-ruby: could not read the worker's sheet after #{@read_retries} attempts (corrupt or still syncing)"
    end

    def wait_for_change(baseline)
      return if baseline.nil?
      max_polls = [(@change_timeout.to_f / @poll_interval).ceil, 1].max
      max_polls.times do
        return if safe_content_tag != baseline
        @sleeper.call(@poll_interval)
      end
    end

    def safe_content_tag
      @graph.content_tag(@item_id)
    rescue StandardError
      nil
    end

    def handle_stdin(store)
      line = @stdin_io.gets
      return :eof if line.nil?
      result = @pause.write_stdin(store.path, line.chomp)
      raise "human-ruby: stdin write failed: #{result.error}" unless result.ok
      store.commit
      :ok
    end

    def handle_extension(state, store)
      request = state["extension"] || {}
      response, error = @pause.dispatch_extension(request["kind"], request["args"])
      result = @pause.write_extension(store.path, response, error)
      raise "human-ruby: extension write failed: #{result.error}" unless result.ok
      store.commit
    end

    def stream_stdout(state, printed)
      lines = state["stdout"] || []
      return printed if lines.length <= printed
      lines[printed..].each { |line| @out.puts(line) }
      @out.flush
      lines.length
    end

    def default_read_state(path)
      output, status = Open3.capture2(
        "python3", READER_SCRIPT, stdin_data: JSON.generate(path: path), err: File::NULL
      )
      return { "ok" => false, "error" => "reader process failed" } unless status.success?
      JSON.parse(output)
    rescue JSON::ParserError
      { "ok" => false, "error" => "reader returned invalid JSON" }
    end

    def teardown
      revoke_open_link
      expire_open_hit
    end

    def revoke_open_link
      return unless @item_id && @open_permission
      @graph.revoke(@item_id, @open_permission)
    rescue StandardError => e
      @err.puts "human-ruby: warning: failed to revoke the anonymous edit link — it may still grant write access (#{e.message})"
    end

    def expire_open_hit
      return unless @open_hit
      @mturk.expire(@open_hit)
    rescue StandardError => e
      @err.puts "human-ruby: warning: failed to expire HIT #{@open_hit} (#{e.message})"
    end

    def remote_name
      @remote_name ||= "human-ruby-#{SecureRandom.hex(8)}.xlsx"
    end
  end
end
