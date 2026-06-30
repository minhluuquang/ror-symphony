module Api
  module V1
    class BaseController < ActionController::API
      private

      def issue_json(issue)
        issue.as_json(
          only: %i[
            issue_id
            identifier
            title
            state
            runtime_status
            workspace_path
            tracker_payload
            runtime_payload
            last_seen_at
            last_transition_at
          ]
        )
      end

      def session_json(session)
        session.as_json(
          only: %i[
            session_id
            issue_id
            issue_identifier
            status
            attempt
            input_tokens
            output_tokens
            total_tokens
            started_at
            ended_at
            last_event
            error
          ]
        )
      end

      def event_json(event)
        event.as_json(
          only: %i[
            id
            issue_id
            issue_identifier
            session_id
            orchestrator_command_id
            event_type
            payload
            occurred_at
          ]
        )
      end
    end
  end
end
