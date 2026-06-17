require "securerandom"
require_relative "platform"
require_relative "sheet_store"
require_relative "mturk_hit"
require_relative "mturk_client"

module HumanRuby
  class MTurkPlatform
    include Platform

    Dispatch = Struct.new(:dispatch_id, :item_id, :store, :hit_id, :permission_id, :baseline,
                          :assignment, :result, keyword_init: true)
    Handle = Struct.new(:dispatch_id, keyword_init: true)

    def initialize(xlsx_path, graph:, mturk:,
                   title: "Run a Ruby program by hand — no coding (spreadsheet task)",
                   description: "Stand in for the computer and run a real Ruby program by hand, " \
                                "one step at a time in a spreadsheet. No coding, short how-to video, " \
                                "paid even if you get stuck.",
                   video_url: MTurkHit::VIDEO_URL, demo_url: MTurkHit::DEMO_URL,
                   estimated_minutes: MTurkHit::ESTIMATED_MINUTES,
                   reward: "0.05", assignment_duration: 3600, lifetime: 86_400,
                   folder: "human-ruby",
                   err: $stderr, verbose: false,
                   poll_interval: 5, change_timeout: 120, sleeper: nil)
      @xlsx_path = xlsx_path
      @graph = graph
      @mturk = mturk
      @title = title
      @description = description
      @video_url = video_url
      @demo_url = demo_url
      @estimated_minutes = estimated_minutes
      @reward = reward
      @assignment_duration = assignment_duration
      @lifetime = lifetime
      @folder = folder
      @err = err
      @verbose = verbose
      @poll_interval = poll_interval
      @change_timeout = change_timeout
      @sleeper = sleeper || ->(secs) { sleep secs }
      @dispatches = {}
    end

    def post(dispatch_id:, seed_path: nil, reward: nil, estimated_minutes: nil)
      copy = @graph.provision_copy(seed_path || @xlsx_path, folder: @folder)
      store = OneDriveStore.new(@graph, copy[:item_id])
      baseline = safe_content_tag(copy[:item_id])
      hit = post_hit(copy[:url], reward: reward || @reward, estimated_minutes: estimated_minutes || @estimated_minutes)
      dispatch = Dispatch.new(
        dispatch_id: dispatch_id, item_id: copy[:item_id], store: store,
        hit_id: hit.hit_id, permission_id: copy[:permission_id], baseline: baseline
      )
      @dispatches[dispatch_id] = dispatch
      log_post(hit, copy[:url]) if @verbose
      Handle.new(dispatch_id: dispatch_id)
    end

    def poll(handle)
      dispatch = @dispatches.fetch(handle.dispatch_id)
      return dispatch.result if dispatch.result

      assignment = @mturk.submitted_assignment(dispatch.hit_id)
      return nil if assignment.nil?

      dispatch.result = harvest(dispatch, assignment)
    end

    def await(handle)
      dispatch = @dispatches.fetch(handle.dispatch_id)
      max_polls = [(@lifetime.to_f / @poll_interval).ceil, 1].max
      max_polls.times do
        result = poll(handle)
        return result if result

        @sleeper.call(@poll_interval)
      end
      raise "human-ruby: HIT #{dispatch.hit_id} expired after ~#{@lifetime}s with no submission"
    end

    def settle(handle)
      dispatch = @dispatches.fetch(handle.dispatch_id)
      approve(dispatch.assignment)
      dispatch.hit_id = nil
    end

    def teardown
      @dispatches.each_value do |dispatch|
        revoke_link(dispatch)
        dispose_hit(dispatch)
      end
    end

    private

    def post_hit(url, reward:, estimated_minutes:)
      question = MTurkHit.question(edit_url: url, title: @title, video_url: @video_url,
                                   demo_url: @demo_url, estimated_minutes: estimated_minutes)
      @mturk.create_hit(
        question: question, title: @title, description: @description,
        reward: reward, assignment_duration: @assignment_duration, lifetime: @lifetime
      )
    end

    def log_post(hit, edit_url)
      preview = @mturk.respond_to?(:worker_preview_url) ? @mturk.worker_preview_url(hit.hit_type_id) : nil
      message = "human-ruby: posted HIT #{hit.hit_id}"
      message += " — accept it at #{preview}" if preview
      message += " (sheet: #{edit_url})"
      @err.puts message
    end

    def harvest(dispatch, assignment)
      @graph.revoke(dispatch.item_id, dispatch.permission_id) if dispatch.permission_id
      dispatch.permission_id = nil
      dispatch.assignment = assignment
      answer = MTurkClient.parse_answer(assignment.respond_to?(:answer) ? assignment.answer : nil)
      fetch_sheet(dispatch, answer.outcome)
      DispatchResult.new(
        dispatch_id: dispatch.dispatch_id,
        sheet_path: dispatch.store.path,
        worker_id: assignment&.worker_id,
        accepted_at: (assignment.accept_time if assignment.respond_to?(:accept_time)),
        submitted_at: (assignment.submit_time if assignment.respond_to?(:submit_time)),
        outcome: answer.outcome,
        comment: answer.comment
      )
    end

    def approve(assignment)
      return unless assignment

      @mturk.approve(assignment.assignment_id)
    rescue StandardError => e
      @err.puts "human-ruby: warning: could not approve assignment #{assignment.assignment_id} (#{e.message})"
    end

    def fetch_sheet(dispatch, outcome)
      return dispatch.store.refresh if outcome == :stuck

      read_after_change(dispatch)
    end

    def read_after_change(dispatch)
      wait_for_change(dispatch)
      dispatch.store.refresh
    end

    def wait_for_change(dispatch)
      return if dispatch.baseline.nil?

      max_polls = [(@change_timeout.to_f / @poll_interval).ceil, 1].max
      max_polls.times do
        return if safe_content_tag(dispatch.item_id) != dispatch.baseline

        @sleeper.call(@poll_interval)
      end
    end

    def safe_content_tag(item_id)
      @graph.content_tag(item_id)
    rescue StandardError
      nil
    end

    def revoke_link(dispatch)
      return unless dispatch.permission_id

      @graph.revoke(dispatch.item_id, dispatch.permission_id)
      dispatch.permission_id = nil
    rescue StandardError => e
      @err.puts "human-ruby: warning: failed to revoke the anonymous edit link — it may still grant write access (#{e.message})"
    end

    def dispose_hit(dispatch)
      return unless dispatch.hit_id

      hit_id = dispatch.hit_id
      expire_quietly(hit_id)
      delete_quietly(hit_id)
      dispatch.hit_id = nil
    end

    def expire_quietly(hit_id)
      @mturk.expire(hit_id)
    rescue StandardError => e
      @err.puts "human-ruby: warning: failed to expire HIT #{hit_id} (#{e.message})"
    end

    def delete_quietly(hit_id)
      return unless @mturk.respond_to?(:delete)

      @mturk.delete(hit_id)
    rescue StandardError => e
      @err.puts "human-ruby: HIT #{hit_id} expired but not deleted (likely accepted — it will be paid): #{e.message}" if @verbose
    end
  end
end
