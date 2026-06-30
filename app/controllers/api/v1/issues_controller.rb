module Api
  module V1
    class IssuesController < BaseController
      def show
        issue = IssueMirror.find_by(identifier: params[:identifier])
        return render json: { error: "issue not found" }, status: :not_found if issue.blank?

        sessions = SessionMirror.where(issue_id: issue.issue_id).order(updated_at: :desc)
        events = OrchestratorEvent.where(issue_id: issue.issue_id).order(occurred_at: :desc, id: :desc).limit(20)

        render json: issue_json(issue).merge(
          issue: issue_json(issue),
          sessions: sessions.map { |session| session_json(session) },
          recent_events: events.map { |event| event_json(event) }
        )
      end
    end
  end
end
