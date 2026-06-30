require "test_helper"

class Symphony::DynamicTools::LinearGraphqlTest < ActiveSupport::TestCase
  class StubClient
    attr_reader :calls

    def initialize(result: { "ok" => true }, error: nil)
      @result = result
      @error = error
      @calls = []
    end

    def query(query, variables:, operation_name:)
      @calls << {
        query: query,
        variables: variables,
        operation_name: operation_name
      }
      raise @error if @error

      @result
    end
  end

  test "executes one graphql operation and returns structured success" do
    client = StubClient.new(result: { "issue" => { "id" => "issue-1" } })
    tool = Symphony::DynamicTools::LinearGraphql.new(client: client)

    result = tool.call(
      "query" => "query Issue($id: String!) { issue(id: $id) { id } }",
      "variables" => { "id" => "issue-1" },
      "operationName" => "Issue"
    )

    assert_equal true, result.fetch("ok")
    assert_equal "linear_graphql", result.fetch("tool")
    assert_equal({ "issue" => { "id" => "issue-1" } }, result.fetch("data"))
    assert_equal 1, client.calls.size
    assert_equal "Issue", client.calls.first.fetch(:operation_name)
    assert_equal({ "id" => "issue-1" }, client.calls.first.fetch(:variables))
  end

  test "rejects invalid input and multiple operations without calling Linear" do
    client = StubClient.new
    tool = Symphony::DynamicTools::LinearGraphql.new(client: client)

    invalid = tool.call("query" => "query One { viewer { id } } query Two { viewer { name } }")
    assert_equal false, invalid.fetch("ok")
    assert_equal "invalid_input", invalid.dig("error", "type")
    assert_equal 2, invalid.dig("error", "operation_count")
    assert_empty client.calls

    variables = tool.call("query" => "query One { viewer { id } }", "variables" => "not-object")
    assert_equal "variables must be an object", variables.dig("error", "message")
    assert_empty client.calls
  end

  test "accepts anonymous selection as a single operation" do
    client = StubClient.new(result: { "viewer" => { "id" => "user-1" } })
    tool = Symphony::DynamicTools::LinearGraphql.new(client: client)

    result = tool.call("query" => "{ viewer { id } }")

    assert_equal true, result.fetch("ok")
    assert_equal 1, client.calls.size
  end

  test "returns structured graphql and missing auth failures" do
    graphql_error = LinearClient::GraphQLError.new(
      errors: [ { "message" => "Cannot query field" } ],
      data: { "viewer" => nil }
    )
    tool = Symphony::DynamicTools::LinearGraphql.new(client: StubClient.new(error: graphql_error))

    result = tool.call("query" => "query Viewer { viewer { missing } }")

    assert_equal false, result.fetch("ok")
    assert_equal "graphql_error", result.dig("error", "type")
    assert_equal [ { "message" => "Cannot query field" } ], result.dig("error", "errors")
    assert_equal({ "viewer" => nil }, result.dig("error", "data"))

    missing_auth = Symphony::DynamicTools::LinearGraphql.new(
      client: StubClient.new(error: LinearClient::MissingTokenError.new("Linear API token is missing"))
    )
    result = missing_auth.call("query" => "query Viewer { viewer { id } }")

    assert_equal "missing_auth", result.dig("error", "type")
  end

  test "definition advertises the expected tool contract" do
    definition = Symphony::DynamicTools::LinearGraphql.definition

    assert_equal "linear_graphql", definition.fetch("name")
    assert_equal [ "query" ], definition.dig("input_schema", "required")
    assert_equal "object", definition.dig("input_schema", "properties", "variables", "type")
  end
end
