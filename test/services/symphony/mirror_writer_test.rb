require "test_helper"

class Symphony::MirrorWriterTest < ActiveSupport::TestCase
  setup do
    OrchestratorEvent.delete_all
    SessionMirror.delete_all
    IssueMirror.delete_all
    OrchestratorCommand.delete_all
    OrchestratorRun.delete_all
    @settings = Symphony::ConfigResolver.new("tracker" => { "project_slug" => "ops" }).resolve
    @run = OrchestratorRun.create!(status: "starting", started_at: Time.current, config_snapshot: @settings.to_h)
    @writer = Symphony::MirrorWriter.new(orchestrator_run: @run, settings: @settings)
  end

  test "updates run heartbeat" do
    now = Time.zone.parse("2026-06-23 00:00:00")

    @writer.heartbeat!(now: now)

    assert_equal "running", @run.reload.status
    assert_equal now.to_i, @run.last_heartbeat_at.to_i
  end

  test "upserts issues sessions and appends events" do
    snapshot = Symphony::PollCycle::Snapshot.new(
      at: Time.current,
      issues: [
        {
          issue: issue,
          runtime_status: "completed",
          runtime_payload: { attempt: 1 }
        }
      ],
      sessions: [
        {
          session_id: "SYM-1-1",
          issue_id: "issue-1",
          issue_identifier: "SYM-1",
          status: "completed",
          attempt: 1,
          input_tokens: 1,
          output_tokens: 2,
          total_tokens: 3,
          started_at: Time.current,
          ended_at: Time.current,
          last_event: {},
          error: nil
        }
      ],
      events: [
        {
          event_type: "issue.completed",
          issue_id: "issue-1",
          issue_identifier: "SYM-1",
          session_id: "SYM-1-1",
          payload: { attempt: 1 },
          occurred_at: Time.current
        }
      ]
    )

    @writer.write_snapshot(snapshot)
    @writer.write_snapshot(snapshot)

    assert_equal 1, IssueMirror.count
    assert_equal 1, SessionMirror.count
    assert_equal 2, OrchestratorEvent.count
    assert_equal "completed", IssueMirror.first.runtime_status
  end

  private

  def issue
    symphony_issue(
      id: "issue-1",
      identifier: "SYM-1",
      title: "Test"
    )
  end
end
