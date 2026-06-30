require "json"
require "net/http"
require "uri"

class LinearClient
  Error = Class.new(StandardError)
  MissingTokenError = Class.new(Error)

  class HttpError < Error
    attr_reader :status, :body

    def initialize(status:, body:)
      @status = status
      @body = body
      super("Linear API returned HTTP #{status}")
    end

    def to_h
      {
        "type" => "http_error",
        "message" => message,
        "status" => status,
        "body" => body
      }
    end
  end

  class ResponseError < Error
    attr_reader :body

    def initialize(message, body: nil)
      @body = body
      super(message)
    end

    def to_h
      {
        "type" => "response_error",
        "message" => message,
        "body" => body
      }
    end
  end

  class GraphQLError < Error
    attr_reader :errors, :data

    def initialize(errors:, data: nil)
      @errors = Array(errors)
      @data = data
      super(error_message)
    end

    def to_h
      {
        "type" => "graphql_error",
        "message" => message,
        "errors" => errors,
        "data" => data
      }
    end

    private

    def error_message
      messages = errors.filter_map do |error|
        error.respond_to?(:[]) ? error["message"] || error[:message] : error.to_s
      end

      (messages.presence || [ "Linear GraphQL request failed" ]).join(", ")
    end
  end

  DEFAULT_ENDPOINT = "https://api.linear.app/graphql"
  TOKEN_ENV_KEYS = [ "LINEAR_API_KEY", "LINEAR_API_TOKEN" ].freeze

  def initialize(token: :env, endpoint: nil, read_timeout: 15, open_timeout: 5)
    @token_source = token
    @endpoint = endpoint || ENV["LINEAR_GRAPHQL_URL"].presence || DEFAULT_ENDPOINT
    @read_timeout = read_timeout
    @open_timeout = open_timeout
  end

  def query(query, variables: {}, operation_name: nil)
    execute(query: query, variables: variables, operation_name: operation_name)
  end

  def execute(query:, variables: {}, operation_name: nil)
    raise MissingTokenError, "Linear API token is missing" if token.blank?

    payload = {
      "query" => query.to_s,
      "variables" => variables || {}
    }
    payload["operationName"] = operation_name if operation_name.present?

    response = perform_request(payload)
    parse_response(response)
  end

  private

  def token
    @token ||= resolve_token
  end

  def resolve_token
    return @token_source if @token_source != :env

    TOKEN_ENV_KEYS.each do |key|
      value = ENV[key].to_s.strip
      return value if value.present?
    end

    nil
  end

  def perform_request(payload)
    uri = URI(@endpoint)
    request = Net::HTTP::Post.new(uri.request_uri)
    request["Accept"] = "application/json"
    request["Content-Type"] = "application/json"
    request["Authorization"] = token
    request.body = JSON.generate(payload)

    Net::HTTP.start(
      uri.hostname,
      uri.port,
      use_ssl: uri.scheme == "https",
      open_timeout: @open_timeout,
      read_timeout: @read_timeout
    ) do |http|
      http.request(request)
    end
  rescue URI::InvalidURIError => e
    raise Error, "invalid Linear GraphQL endpoint: #{e.message}"
  rescue Timeout::Error, SystemCallError, SocketError => e
    raise Error, "Linear request failed: #{e.class}: #{e.message}"
  end

  def parse_response(response)
    status = response.code.to_i
    body = response.body.to_s
    raise HttpError.new(status: status, body: body) unless status.between?(200, 299)

    json = JSON.parse(body)
    raise ResponseError.new("Linear API response must be a JSON object", body: body) unless json.is_a?(Hash)

    raise GraphQLError.new(errors: json["errors"], data: json["data"]) if json["errors"].present?
    raise ResponseError.new("Linear API response is missing data", body: body) unless json.key?("data")

    json["data"]
  rescue JSON::ParserError => e
    raise ResponseError.new("invalid Linear API JSON response: #{e.message}", body: body)
  end
end
