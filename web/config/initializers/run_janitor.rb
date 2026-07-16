# Active runs live inside a job thread of the server process; a restart
# orphans them in a forever-"running" state with live OneDrive edit links.
# On server boot, fail every run the dead process left behind and revoke its
# links, so the terminal tells the submitter to resubmit instead of hanging.
# Server-only: a `rails runner`/console session must not reap the runs of a
# live server.
Rails.application.config.after_initialize do
  next unless defined?(Rails::Server) || ENV["SOLID_QUEUE_IN_PUMA"].present?

  Thread.new do
    Rails.application.executor.wrap do
      stale = Run.where(status: %w[queued compiling running waiting_stdin])
      next if stale.none?

      graph = nil
      begin
        graph = HumanRuby::GraphClient.new(interactive: false)
        graph = nil unless graph.authenticated?
        graph&.authenticate!
      rescue StandardError
        graph = nil
      end

      stale.find_each do |run|
        run.segments.where.not(permission_id: nil).find_each do |segment|
          begin
            graph&.revoke(segment.item_id, segment.permission_id)
            segment.update!(permission_id: nil)
          rescue StandardError
            nil
          end
        end
        run.segments.where(status: %w[open claimed]).update_all(status: "cancelled", updated_at: Time.current)
        run.terminal_events.create!(kind: "system", body: "run interrupted by a server restart — resubmit the program")
        run.update!(status: "failed", error: "interrupted by server restart")
        Rails.logger.info("run_janitor: failed orphaned run #{run.token}")
      end
    end
  rescue StandardError => e
    Rails.logger.error("run_janitor: #{e.class}: #{e.message}")
  end
end
