require "test_helper"

class Symphony::DynamicTools::RouterTest < ActiveSupport::TestCase
  class StubTool
    attr_reader :inputs

    def initialize
      @inputs = []
    end

    def definition
      { "name" => "stub_tool" }
    end

    def call(input)
      @inputs << input
      {
        "ok" => true,
        "tool" => "stub_tool",
        "data" => input
      }
    end
  end

  test "routes supported tool calls" do
    tool = StubTool.new
    router = Symphony::DynamicTools::Router.new(tools: { stub_tool: tool })

    result = router.call(tool_name: "stub_tool", input: { "hello" => "world" })

    assert_equal true, result.fetch("ok")
    assert_equal({ "hello" => "world" }, result.fetch("data"))
    assert_equal [ { "hello" => "world" } ], tool.inputs
    assert_equal [ { "name" => "stub_tool" } ], router.definitions
  end

  test "fails unsupported tools quickly" do
    router = Symphony::DynamicTools::Router.new(tools: {})

    result = router.call(tool_name: "missing_tool", input: { "ignored" => true })

    assert_equal false, result.fetch("ok")
    assert_equal "missing_tool", result.fetch("tool")
    assert_equal "unsupported_tool", result.dig("error", "type")
  end

  test "default router advertises linear graphql" do
    router = Symphony::DynamicTools::Router.new(linear_client: Object.new)

    assert_equal [ "linear_graphql" ], router.definitions.map { |definition| definition.fetch("name") }
  end
end
