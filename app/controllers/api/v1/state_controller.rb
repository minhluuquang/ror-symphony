module Api
  module V1
    class StateController < BaseController
      def show
        run = OrchestratorRun.latest_first.first
        stale_after_ms = stale_after_ms_for(run)
        stale = run.blank? || run.stale?(threshold_ms: stale_after_ms)

        render json: {
          health: {
            status: run&.status || "missing",
            stale: stale,
            last_heartbeat_at: run&.last_heartbeat_at,
            stale_after_ms: stale_after_ms,
            orchestrator_run_id: run&.id
          },
          stale: stale,
          counts: counts,
          issues: IssueMirror.order(:identifier).map { |issue| issue_json(issue) },
          sessions: SessionMirror.order(updated_at: :desc).limit(50).map { |session| session_json(session) },
          running_sessions: sessions_with_status("running"),
          blocked_sessions: sessions_with_status("blocked"),
          retry_queue: IssueMirror.where(runtime_status: "retrying").order(:identifier).map { |issue| issue_json(issue) },
          token_totals: token_totals,
          rate_limit: latest_rate_limit,
          latest_errors: latest_errors,
          recent_commands: OrchestratorCommand.order(requested_at: :desc, id: :desc).limit(10).map { |command| command_json(command) },
          recent_events: OrchestratorEvent.order(occurred_at: :desc, id: :desc).limit(20).map { |event| event_json(event) }
        }
      end

      private

      def counts
        grouped = IssueMirror.group(:runtime_status).count
        {
          issues: IssueMirror.count,
          running: grouped["running"].to_i,
          retrying: grouped["retrying"].to_i,
          blocked: grouped["blocked"].to_i,
          completed: grouped["completed"].to_i,
          failed: grouped["failed"].to_i,
          released: grouped["released"].to_i,
          sessions: SessionMirror.count
        }
      end

      def sessions_with_status(status)
        SessionMirror.where(status: status).order(updated_at: :desc).limit(25).map { |session| session_json(session) }
      end

      def token_totals
        {
          input_tokens: SessionMirror.sum(:input_tokens),
          output_tokens: SessionMirror.sum(:output_tokens),
          total_tokens: SessionMirror.sum(:total_tokens),
          sessions: SessionMirror.count
        }
      end

      def latest_rate_limit
        event = OrchestratorEvent
          .where("event_type LIKE ?", "%rate_limit%")
          .order(occurred_at: :desc, id: :desc)
          .first

        return { latest: nil } if event.blank?

        { latest: event_json(event), snapshot: event.payload }
      end

      def latest_errors
        events = OrchestratorEvent
          .where("event_type LIKE ? OR event_type LIKE ? OR event_type LIKE ?", "%failed%", "%error%", "%crashed%")
          .order(occurred_at: :desc, id: :desc)
          .limit(10)
        sessions = SessionMirror
          .where.not(error: [ nil, "" ])
          .order(updated_at: :desc)
          .limit(10)

        {
          events: events.map { |event| event_json(event) },
          sessions: sessions.map { |session| session_json(session) }
        }
      end

      def command_json(command)
        command.as_json(only: %i[id command_type status payload requested_at started_at completed_at expired_at error orchestrator_run_id])
      end

      def stale_after_ms_for(run)
        run&.config_snapshot&.dig("orchestrator", "stale_after_ms") || Symphony::ConfigResolver.load.stale_after_ms
      rescue Symphony::WorkflowLoader::Error, Symphony::ConfigResolver::Error
        15_000
      end
    end
  end
end
