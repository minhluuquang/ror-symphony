require "test_helper"

class Api::V1::StateControllerTest < ActionDispatch::IntegrationTest
  setup do
    OrchestratorEvent.delete_all
    SessionMirror.delete_all
    IssueMirror.delete_all
    OrchestratorRun.delete_all
  end

  test "returns state from mirrors" do
    run = OrchestratorRun.create!(
      status: "running",
      started_at: Time.current,
      last_heartbeat_at: Time.current,
      config_snapshot: { "orchestrator" => { "stale_after_ms" => 15_000 } }
    )
    IssueMirror.create!(
      issue_id: "mem-1",
      identifier: "SYM-1",
      title: "Test",
      state: "Todo",
      runtime_status: "running"
    )
    SessionMirror.create!(
      session_id: "session-1",
      issue_id: "mem-1",
      issue_identifier: "SYM-1",
      status: "running",
      input_tokens: 2,
      output_tokens: 3,
      total_tokens: 5
    )
    SessionMirror.create!(
      session_id: "session-2",
      issue_id: "mem-1",
      issue_identifier: "SYM-1",
      status: "blocked",
      error: "needs approval"
    )
    OrchestratorEvent.create!(
      orchestrator_run: run,
      issue_id: "mem-1",
      issue_identifier: "SYM-1",
      event_type: "issue.claimed",
      occurred_at: Time.current
    )
    OrchestratorEvent.create!(
      orchestrator_run: run,
      event_type: "codex.rate_limit.updated",
      payload: { "rate_limit" => { "remaining" => 3 } },
      occurred_at: Time.current
    )
    OrchestratorCommand.create!(command_type: "refresh")

    get api_v1_state_path

    assert_response :success
    body = response.parsed_body
    assert_equal false, body["stale"]
    assert_equal 1, body.dig("counts", "running")
    assert_equal "SYM-1", body.dig("issues", 0, "identifier")
    assert_includes body.fetch("sessions").map { |session| session["session_id"] }, "session-1"
    assert_equal "session-1", body.dig("running_sessions", 0, "session_id")
    assert_equal "session-2", body.dig("blocked_sessions", 0, "session_id")
    assert_equal 5, body.dig("token_totals", "total_tokens")
    assert_equal "codex.rate_limit.updated", body.dig("rate_limit", "latest", "event_type")
    assert_equal "needs approval", body.dig("latest_errors", "sessions", 0, "error")
    assert_equal "refresh", body.dig("recent_commands", 0, "command_type")
  end

  test "reports stale when heartbeat is too old" do
    OrchestratorRun.create!(
      status: "running",
      started_at: 1.minute.ago,
      last_heartbeat_at: 1.minute.ago,
      config_snapshot: { "orchestrator" => { "stale_after_ms" => 15_000 } }
    )

    get api_v1_state_path

    assert_response :success
    assert_equal true, response.parsed_body["stale"]
  end
end
