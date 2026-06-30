require "test_helper"

class DashboardControllerTest < ActionDispatch::IntegrationTest
  setup do
    OrchestratorCommand.delete_all
  end

  test "renders dashboard" do
    get root_path

    assert_response :success
    assert_includes response.body, "ror-symphony"
    assert_includes response.body, "Refresh now"
  end

  test "queues refresh command from dashboard" do
    post dashboard_refresh_path

    assert_redirected_to root_path
    command = OrchestratorCommand.last
    assert_equal "refresh", command.command_type
    assert_equal "pending", command.status
    assert_equal "dashboard", command.payload["source"]
  end
end
