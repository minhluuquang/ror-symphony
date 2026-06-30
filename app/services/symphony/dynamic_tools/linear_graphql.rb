module Symphony
  module DynamicTools
    class LinearGraphql
      TOOL_NAME = "linear_graphql"

      def self.definition
        {
          "name" => TOOL_NAME,
          "description" => "Execute exactly one Linear GraphQL operation.",
          "input_schema" => {
            "type" => "object",
            "required" => [ "query" ],
            "properties" => {
              "query" => { "type" => "string" },
              "variables" => { "type" => "object" },
              "operationName" => { "type" => "string" }
            }
          }
        }
      end

      def initialize(client: LinearClient.new)
        @client = client
      end

      def definition
        self.class.definition
      end

      def call(input)
        normalized = normalize_input(input)
        return failure("invalid_input", "input must be an object") unless normalized

        query = normalized["query"].to_s
        return failure("invalid_input", "query is required") if query.blank?

        variables = normalized["variables"] || {}
        return failure("invalid_input", "variables must be an object") unless variables.is_a?(Hash)

        operation_name = normalized["operationName"] || normalized["operation_name"]
        return failure("invalid_input", "operationName must be a string") if operation_name.present? && !operation_name.is_a?(String)

        count = operation_count(query)
        return failure("invalid_input", "exactly one GraphQL operation is required", "operation_count" => count) unless count == 1

        data = @client.query(query, variables: variables, operation_name: operation_name)
        success(data)
      rescue LinearClient::MissingTokenError => e
        failure("missing_auth", e.message)
      rescue LinearClient::GraphQLError => e
        failure("graphql_error", e.message, "errors" => e.errors, "data" => e.data)
      rescue LinearClient::HttpError => e
        failure("http_error", e.message, "status" => e.status, "body" => e.body)
      rescue LinearClient::ResponseError => e
        failure("response_error", e.message, "body" => e.body)
      rescue LinearClient::Error => e
        failure("linear_error", e.message)
      end

      private

      def normalize_input(input)
        return nil unless input.respond_to?(:to_h)

        input.to_h.deep_stringify_keys
      end

      def operation_count(query)
        source = strip_strings_and_comments(query)
        explicit_count = source.scan(/\b(query|mutation|subscription)\b/).size
        return explicit_count if explicit_count.positive?

        source.lstrip.start_with?("{") ? 1 : 0
      end

      def strip_strings_and_comments(query)
        query
          .gsub(/""".*?"""/m, "\"\"")
          .gsub(/"(?:\\.|[^"\\])*"/, "\"\"")
          .gsub(/#.*$/, "")
      end

      def success(data)
        {
          "ok" => true,
          "tool" => TOOL_NAME,
          "data" => data
        }
      end

      def failure(type, message, details = {})
        {
          "ok" => false,
          "tool" => TOOL_NAME,
          "error" => {
            "type" => type,
            "message" => message
          }.merge(details)
        }
      end
    end
  end
end
