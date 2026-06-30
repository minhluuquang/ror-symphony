class DashboardController < ApplicationController
  def index
    @run = OrchestratorRun.latest_first.first
    @issues = IssueMirror.order(:identifier)
    @sessions = SessionMirror.order(updated_at: :desc).limit(20)
    @running_sessions = SessionMirror.where(status: "running").order(updated_at: :desc).limit(10)
    @blocked_sessions = SessionMirror.where(status: "blocked").order(updated_at: :desc).limit(10)
    @retrying_issues = IssueMirror.where(runtime_status: "retrying").order(:identifier)
    @blocked_issues = IssueMirror.where(runtime_status: "blocked").order(:identifier)
    @token_totals = {
      input_tokens: SessionMirror.sum(:input_tokens),
      output_tokens: SessionMirror.sum(:output_tokens),
      total_tokens: SessionMirror.sum(:total_tokens)
    }
    @latest_rate_limit = OrchestratorEvent.where("event_type LIKE ?", "%rate_limit%").order(occurred_at: :desc, id: :desc).first
    @latest_errors = OrchestratorEvent.where("event_type LIKE ? OR event_type LIKE ? OR event_type LIKE ?", "%failed%", "%error%", "%crashed%").order(occurred_at: :desc, id: :desc).limit(10)
    @commands = OrchestratorCommand.order(requested_at: :desc, id: :desc).limit(10)
    @events = OrchestratorEvent.order(occurred_at: :desc, id: :desc).limit(20)
    @counts = IssueMirror.group(:runtime_status).count
  end

  def refresh
    command = OrchestratorCommand.create!(
      command_type: "refresh",
      status: "pending",
      payload: { source: "dashboard" },
      requested_at: Time.current
    )

    redirect_to root_path, notice: "Refresh command ##{command.id} queued."
  end
end
