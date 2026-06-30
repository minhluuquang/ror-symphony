module Symphony
  class MirrorWriter
    def initialize(orchestrator_run:, settings:)
      @orchestrator_run = orchestrator_run
      @settings = settings
    end

    def heartbeat!(now: Time.current)
      @orchestrator_run.heartbeat!(at: now)
    end

    def write_snapshot(snapshot)
      IssueMirror.transaction do
        snapshot.issues.each { |issue_snapshot| upsert_issue(issue_snapshot, snapshot.at) }
        snapshot.sessions.each { |session_snapshot| upsert_session(session_snapshot) }
        snapshot.events.each { |event_snapshot| append_event(event_snapshot) }
      end
    end

    def mark_stopped!(now: Time.current)
      @orchestrator_run.stop!(at: now)
      append_event(event_type: "orchestrator.stopped", payload: {}, occurred_at: now)
    end

    def mark_crashed!(error, now: Time.current)
      @orchestrator_run.crash!(error.to_s, at: now)
      append_event(event_type: "orchestrator.crashed", payload: { error: error.to_s }, occurred_at: now)
    end

    private

    def upsert_issue(snapshot, now)
      issue = snapshot.fetch(:issue)
      mirror = IssueMirror.find_or_initialize_by(issue_id: issue.id)
      mirror.assign_attributes(
        identifier: issue.identifier,
        title: issue.title,
        state: issue.state,
        runtime_status: snapshot.fetch(:runtime_status),
        workspace_path: PathSafety.workspace_path(root: @settings.workspace_root, identifier: issue.identifier).to_s,
        tracker_payload: issue.to_h,
        runtime_payload: snapshot.fetch(:runtime_payload),
        last_seen_at: now,
        last_transition_at: now
      )
      mirror.save!
    end

    def upsert_session(snapshot)
      session = SessionMirror.find_or_initialize_by(session_id: snapshot.fetch(:session_id))
      session.assign_attributes(snapshot)
      session.save!
    end

    def append_event(snapshot)
      OrchestratorEvent.create!(
        orchestrator_run: @orchestrator_run,
        issue_id: snapshot[:issue_id],
        issue_identifier: snapshot[:issue_identifier],
        session_id: snapshot[:session_id],
        orchestrator_command_id: snapshot[:orchestrator_command_id],
        event_type: snapshot.fetch(:event_type),
        payload: snapshot[:payload] || {},
        occurred_at: snapshot[:occurred_at] || Time.current
      )
    end
  end
end
