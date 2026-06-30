require "test_helper"

class LinearClientTest < ActiveSupport::TestCase
  Response = Struct.new(:code, :body)

  class CapturingHttp
    attr_reader :requests

    def initialize(response)
      @response = response
      @requests = []
    end

    def request(request)
      @requests << request
      @response
    end
  end

  test "posts graphql with token from environment" do
    response = Response.new("200", JSON.generate("data" => { "viewer" => { "id" => "user-1" } }))
    http = CapturingHttp.new(response)
    start_args = nil

    with_env("LINEAR_API_KEY" => "lin-token", "LINEAR_API_TOKEN" => nil) do
      with_http_start(http) do |args|
        result = LinearClient.new(endpoint: "https://linear.test/graphql").query(
          "query Viewer { viewer { id } }",
          variables: { "a" => 1 },
          operation_name: "Viewer"
        )

        start_args = args.fetch(:start)
        assert_equal({ "viewer" => { "id" => "user-1" } }, result)
      end
    end

    request = http.requests.first
    assert_equal [ "linear.test", 443, { use_ssl: true, open_timeout: 5, read_timeout: 15 } ], start_args
    assert_equal "lin-token", request["Authorization"]
    assert_equal "application/json", request["Accept"]
    assert_equal "application/json", request["Content-Type"]

    payload = JSON.parse(request.body)
    assert_equal "query Viewer { viewer { id } }", payload["query"]
    assert_equal({ "a" => 1 }, payload["variables"])
    assert_equal "Viewer", payload["operationName"]
  end

  test "raises structured graphql errors" do
    response = Response.new(
      "200",
      JSON.generate(
        "data" => { "issue" => nil },
        "errors" => [
          { "message" => "Field failed", "path" => [ "issue" ] }
        ]
      )
    )
    http = CapturingHttp.new(response)

    error = assert_raises(LinearClient::GraphQLError) do
      with_http_start(http) do
        LinearClient.new(token: "lin-token").query("query Broken { issue { id } }")
      end
    end

    assert_equal "Field failed", error.message
    assert_equal [ { "message" => "Field failed", "path" => [ "issue" ] } ], error.errors
    assert_equal({ "issue" => nil }, error.data)
    assert_equal "graphql_error", error.to_h.fetch("type")
  end

  test "raises for missing auth token" do
    with_env("LINEAR_API_KEY" => nil, "LINEAR_API_TOKEN" => nil) do
      assert_raises(LinearClient::MissingTokenError) do
        LinearClient.new.query("query Viewer { viewer { id } }")
      end
    end
  end

  test "raises for http and malformed json responses" do
    http_error = CapturingHttp.new(Response.new("500", "upstream down"))

    assert_raises(LinearClient::HttpError) do
      with_http_start(http_error) do
        LinearClient.new(token: "lin-token").query("query Viewer { viewer { id } }")
      end
    end

    bad_json = CapturingHttp.new(Response.new("200", "{"))
    assert_raises(LinearClient::ResponseError) do
      with_http_start(bad_json) do
        LinearClient.new(token: "lin-token").query("query Viewer { viewer { id } }")
      end
    end
  end

  private

  def with_env(values)
    previous = values.keys.to_h { |key| [ key, ENV[key] ] }
    values.each do |key, value|
      value.nil? ? ENV.delete(key) : ENV[key] = value
    end

    yield
  ensure
    previous.each do |key, value|
      value.nil? ? ENV.delete(key) : ENV[key] = value
    end
  end

  def with_http_start(http)
    calls = {}
    original = Net::HTTP.method(:start)
    Net::HTTP.define_singleton_method(:start) do |host, port, **options, &block|
      calls[:start] = [ host, port, options ]
      block.call(http)
    end

    yield calls
  ensure
    Net::HTTP.define_singleton_method(:start, original)
  end
end
