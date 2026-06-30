require "test_helper"

class Api::V1::RefreshControllerTest < ActionDispatch::IntegrationTest
  setup do
    OrchestratorCommand.delete_all
  end

  test "creates pending refresh command" do
    post api_v1_refresh_path

    assert_response :accepted
    command = OrchestratorCommand.last
    body = response.parsed_body

    assert_equal "refresh", command.command_type
    assert_equal "pending", command.status
    assert_equal command.id, body.dig("command", "id")
  end
end
