require "json"

module Symphony
  module Agents
    class CodexEventParser
      ParseResult = Struct.new(:kind, :message, :event, :terminal_outcome, keyword_init: true)

      TYPE_ALIASES = {
        "session_initialized" => "codex.session.initialized",
        "thread_started" => "codex.thread.started",
        "thread_created" => "codex.thread.started",
        "turn_started" => "codex.turn.started",
        "turn_delta" => "codex.turn.delta",
        "turn_message" => "codex.turn.message",
        "turn_completed" => "codex.turn.completed",
        "completed" => "codex.turn.completed",
        "turn_failed" => "codex.turn.failed",
        "failed" => "codex.turn.failed",
        "error" => "codex.turn.failed",
        "turn_cancelled" => "codex.turn.cancelled",
        "turn_canceled" => "codex.turn.cancelled",
        "cancelled" => "codex.turn.cancelled",
        "canceled" => "codex.turn.cancelled",
        "token_usage" => "codex.tokens.used",
        "tokens_used" => "codex.tokens.used",
        "usage" => "codex.tokens.used",
        "rate_limit" => "codex.rate_limit.updated",
        "rate_limits" => "codex.rate_limit.updated",
        "rate_limit_snapshot" => "codex.rate_limit.updated",
        "approval_requested" => "codex.turn.blocked",
        "user_input_requested" => "codex.turn.blocked",
        "mcp_elicitation_requested" => "codex.turn.blocked"
      }.freeze

      TERMINAL_OUTCOMES = {
        "codex.turn.completed" => "success",
        "codex.turn.failed" => "failure",
        "codex.turn.cancelled" => "cancelled",
        "codex.turn.blocked" => "blocked"
      }.freeze

      MAX_MALFORMED_LINE_LENGTH = 500

      def parse_line(line, occurred_at: Time.current)
        text = line.to_s.strip
        return ParseResult.new(kind: :empty) if text.empty?

        message = JSON.parse(text)
        return invalid_message(message, occurred_at) unless message.is_a?(Hash)
        return ParseResult.new(kind: :response, message: message) if response?(message)

        event = normalize_notification(message, occurred_at)
        ParseResult.new(
          kind: :notification,
          message: message,
          event: event,
          terminal_outcome: terminal_outcome_for(event)
        )
      rescue JSON::ParserError => e
        event = protocol_event(
          "codex.protocol.malformed_line",
          { line: truncate(text), error: e.message },
          occurred_at
        )
        ParseResult.new(kind: :malformed, event: event)
      end

      def terminal_outcome_for(event)
        TERMINAL_OUTCOMES[event[:event_type]]
      end

      private

      def response?(message)
        message.key?("id") && (message.key?("result") || message.key?("error"))
      end

      def invalid_message(message, occurred_at)
        event = protocol_event(
          "codex.protocol.invalid_message",
          { message: message, error: "expected JSON-RPC object" },
          occurred_at
        )
        ParseResult.new(kind: :malformed, message: message, event: event)
      end

      def normalize_notification(message, occurred_at)
        method = message["method"]
        params = normalize_payload(message["params"])
        raw_type = params["event_type"] || params["type"] || params["event"] || method || "message"

        {
          event_type: normalize_event_type(raw_type),
          payload: params.merge("raw_method" => method).compact,
          occurred_at: occurred_at
        }
      end

      def normalize_payload(params)
        return {} if params.nil?
        return params if params.is_a?(Hash)

        { "value" => params }
      end

      def normalize_event_type(raw_type)
        raw = raw_type.to_s
        key = raw.downcase.gsub(/[^a-z0-9]+/, "_").gsub(/\A_+|_+\z/, "")
        return TYPE_ALIASES.fetch(key) if TYPE_ALIASES.key?(key)

        dotted = raw.downcase.tr("/", ".")
        dotted.start_with?("codex.") ? dotted : "codex.#{dotted}"
      end

      def protocol_event(event_type, payload, occurred_at)
        {
          event_type: event_type,
          payload: payload,
          occurred_at: occurred_at
        }
      end

      def truncate(text)
        return text if text.length <= MAX_MALFORMED_LINE_LENGTH

        "#{text[0, MAX_MALFORMED_LINE_LENGTH]}..."
      end
    end
  end
end
