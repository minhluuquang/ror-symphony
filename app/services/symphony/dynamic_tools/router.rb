module Symphony
  module DynamicTools
    class Router
      def initialize(tools: nil, linear_client: LinearClient.new)
        @tools = normalize_tools(tools || {
          LinearGraphql::TOOL_NAME => LinearGraphql.new(client: linear_client)
        })
      end

      def definitions
        @tools.values.map(&:definition)
      end

      def call(tool_name: nil, name: nil, input:)
        tool_name ||= name
        tool_name = tool_name.to_s
        tool = @tools[tool_name]
        return unsupported_tool(tool_name) unless tool

        tool.call(input)
      rescue StandardError => e
        {
          "ok" => false,
          "tool" => tool_name,
          "error" => {
            "type" => "tool_error",
            "message" => e.message
          }
        }
      end

      private

      def normalize_tools(tools)
        case tools
        when Array
          tools.index_by { |tool| tool.definition.fetch("name").to_s }
        else
          tools.to_h.transform_keys(&:to_s)
        end
      end

      def unsupported_tool(tool_name)
        {
          "ok" => false,
          "tool" => tool_name,
          "error" => {
            "type" => "unsupported_tool",
            "message" => "unsupported dynamic tool: #{tool_name}"
          }
        }
      end
    end
  end
end
