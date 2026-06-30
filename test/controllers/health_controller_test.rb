require "test_helper"

class HealthControllerTest < ActionDispatch::IntegrationTest
  test "returns ok" do
    get "/health"

    assert_response :success
    assert_equal "OK", response.body
  end
end
