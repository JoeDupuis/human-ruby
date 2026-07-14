class PoolPlatform
  include HumanRuby::Platform

  Dispatch = Struct.new(:dispatch_id, :segment, :store, :baseline, :last_tag, :result, keyword_init: true)
  Handle = Struct.new(:dispatch_id, keyword_init: true)

  def initialize(run, graph:, folder: ENV.fetch("HUMAN_RUBY_POOL_FOLDER", "human-ruby-pool"),
                 poll_interval: 5, change_timeout: 120, lifetime: 86_400, sleeper: nil, err: nil,
                 stdout_sync: nil, peek: SheetPeek.method(:stdout_lines), stop_check: nil)
    @run = run
    @graph = graph
    @folder = folder
    @poll_interval = poll_interval
    @change_timeout = change_timeout
    @lifetime = lifetime
    @sleeper = sleeper || ->(secs) { sleep secs }
    @err = err
    @stdout_sync = stdout_sync
    @peek = peek
    @stop_check = stop_check
    @dispatches = {}
    @position = run.segments.maximum(:position) || 0
  end

  # Pool runs post claimable work; private runs are auto-claimed by their
  # owner at birth — the submitter runs their own program.
  def post(dispatch_id:, seed_path: nil, reward: nil, estimated_minutes: nil)
    copy = @graph.provision_copy(seed_path, folder: @folder)
    @position += 1
    segment = @run.segments.create!(
      position: @position, dispatch_id: dispatch_id,
      status: @run.pool? ? "open" : "claimed",
      claimant_id: (@run.owner_id unless @run.pool?),
      claimed_at: (Time.current unless @run.pool?),
      edit_url: copy[:url], item_id: copy[:item_id], permission_id: copy[:permission_id]
    )
    @dispatches[dispatch_id] = Dispatch.new(
      dispatch_id: dispatch_id, segment: segment,
      store: HumanRuby::OneDriveStore.new(@graph, copy[:item_id]),
      baseline: safe_content_tag(copy[:item_id])
    )
    Handle.new(dispatch_id: dispatch_id)
  end

  def poll(handle)
    dispatch = @dispatches.fetch(handle.dispatch_id)
    return dispatch.result if dispatch.result

    segment = dispatch.segment.reload
    live_peek(dispatch, segment) if segment.claimed? && (@stdout_sync || @stop_check)
    return nil unless segment.submitted?

    dispatch.result = harvest(dispatch, segment)
  end

  def await(handle)
    max_polls = [(@lifetime.to_f / @poll_interval).ceil, 1].max
    max_polls.times do
      result = poll(handle)
      return result if result

      @sleeper.call(@poll_interval)
    end
    raise "human-ruby: segment #{@dispatches.fetch(handle.dispatch_id).segment.token} " \
          "expired after ~#{@lifetime}s with no submission"
  end

  def settle(handle)
    segment = @dispatches.fetch(handle.dispatch_id).segment
    segment.update!(status: "settled") if segment.submitted?
  end

  def teardown
    @dispatches.each_value do |dispatch|
      revoke_link(dispatch)
      segment = dispatch.segment.reload
      segment.update!(status: "cancelled") unless segment.finished?
    end
  end

  private

  # While the worker is filling the sheet, re-download it whenever its change
  # tag moves (Excel-for-web bumps the tag on autosave; between saves this
  # costs one metadata request per poll). Two things come out of each peek:
  # new stdout lines stream to the run's terminal, and if the sheet reads as
  # stopped (exit code, stdin park, program done) the task auto-submits — no
  # "I finished" click needed.
  def live_peek(dispatch, segment)
    tag = safe_content_tag(segment.item_id)
    return if tag.nil? || tag == (dispatch.last_tag || dispatch.baseline)

    dispatch.last_tag = tag
    dispatch.store.refresh
    @stdout_sync&.sync(@peek.call(dispatch.store.path))
    segment.submit(outcome: "done") if @stop_check&.call(dispatch.store.path)
  rescue StandardError => e
    @err&.puts("live peek failed for segment #{segment.token}: #{e.message}")
  end

  def harvest(dispatch, segment)
    revoke_link(dispatch)
    fetch_final_sheet(dispatch, segment)
    HumanRuby::DispatchResult.new(
      dispatch_id: dispatch.dispatch_id,
      sheet_path: dispatch.store.path,
      worker_id: segment.claimant_id,
      accepted_at: segment.claimed_at,
      submitted_at: segment.submitted_at,
      outcome: segment.outcome&.to_sym,
      comment: segment.comment
    )
  end

  # The worker clicks Done in our UI, but Excel-for-web autosave can lag
  # several seconds behind their last edit. A snapshot taken too early is
  # missing the final writes (typically the Exit_code park), which reads as
  # "quit mid-program" and triggers a silent re-post of the same task. So:
  # keep re-downloading until the sheet actually reads as a stop, the worker
  # said they were stuck, or the timeout passes (then hand back the best copy
  # and let the policy judge it).
  def fetch_final_sheet(dispatch, segment)
    dispatch.store.refresh
    return if segment.outcome == "stuck" || @stop_check.nil?

    max_polls = [(@change_timeout.to_f / @poll_interval).ceil, 1].max
    max_polls.times do
      return if @stop_check.call(dispatch.store.path)

      @sleeper.call(@poll_interval)
      dispatch.store.refresh
    end
  end

  def safe_content_tag(item_id)
    @graph.content_tag(item_id)
  rescue StandardError
    nil
  end

  def revoke_link(dispatch)
    segment = dispatch.segment
    return unless segment.permission_id

    @graph.revoke(segment.item_id, segment.permission_id)
    segment.update!(permission_id: nil)
  rescue StandardError => e
    @err&.puts("failed to revoke the edit link for segment #{segment.token}: #{e.message}")
  end
end
