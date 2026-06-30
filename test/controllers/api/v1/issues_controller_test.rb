require "test_helper"

class Api::V1::IssuesControllerTest < ActionDispatch::IntegrationTest
  setup do
    OrchestratorEvent.delete_all
    SessionMirror.delete_all
    IssueMirror.delete_all
  end

  test "returns mirrored issue details" do
    IssueMirror.create!(
      issue_id: "mem-1",
      identifier: "SYM-1",
      title: "Test issue",
      state: "Todo",
      runtime_status: "blocked"
    )
    SessionMirror.create!(
      session_id: "session-1",
      issue_id: "mem-1",
      issue_identifier: "SYM-1",
      status: "blocked"
    )
    OrchestratorEvent.create!(
      issue_id: "mem-1",
      issue_identifier: "SYM-1",
      event_type: "issue.blocked",
      occurred_at: Time.current
    )

    get api_v1_issue_path("SYM-1")

    assert_response :success
    body = response.parsed_body
    assert_equal "SYM-1", body["identifier"]
    assert_equal "blocked", body.dig("issue", "runtime_status")
    assert_equal "session-1", body.dig("sessions", 0, "session_id")
    assert_equal "issue.blocked", body.dig("recent_events", 0, "event_type")
  end

  test "returns not found for missing issue" do
    get api_v1_issue_path("missing")

    assert_response :not_found
  end
end
