module Symphony
  module Agents
    class TokenAccountant
      Summary = Struct.new(:input_tokens, :output_tokens, :total_tokens, keyword_init: true)

      attr_reader :input_tokens, :output_tokens, :total_tokens

      def initialize
        @input_tokens = 0
        @output_tokens = 0
        @total_tokens = 0
      end

      def record_event(event)
        usage = usage_from(event)
        record_usage(usage) if usage
      end

      def record_usage(usage)
        usage = stringify_hash(usage)
        input = integer_from(usage, "input_tokens", "prompt_tokens", "input")
        output = integer_from(usage, "output_tokens", "completion_tokens", "output")
        total = integer_from(usage, "total_tokens", "total")

        if snapshot_usage?(usage)
          @input_tokens = [ @input_tokens, input ].max if input
          @output_tokens = [ @output_tokens, output ].max if output
          @total_tokens = [ @total_tokens, total || input.to_i + output.to_i ].max
        else
          @input_tokens += input.to_i
          @output_tokens += output.to_i
          @total_tokens += total || input.to_i + output.to_i
        end

        summary
      end

      def summary
        Summary.new(
          input_tokens: input_tokens,
          output_tokens: output_tokens,
          total_tokens: total_tokens
        )
      end

      def to_h
        summary.to_h
      end

      private

      def usage_from(event)
        payload = stringify_hash(event[:payload] || event["payload"] || {})
        return payload["usage"] if payload.is_a?(Hash) && payload["usage"].is_a?(Hash)
        return payload["token_usage"] if payload.is_a?(Hash) && payload["token_usage"].is_a?(Hash)
        return payload["tokens"] if payload.is_a?(Hash) && payload["tokens"].is_a?(Hash)

        payload if payload.is_a?(Hash) && token_payload?(payload)
      end

      def token_payload?(payload)
        %w[input_tokens prompt_tokens output_tokens completion_tokens total_tokens total].any? do |key|
          payload.key?(key)
        end
      end

      def snapshot_usage?(usage)
        usage["snapshot"] == true ||
          usage["cumulative"] == true ||
          usage["kind"].to_s == "snapshot"
      end

      def stringify_hash(value)
        return value unless value.respond_to?(:to_h)

        value.to_h.each_with_object({}) do |(key, nested), result|
          result[key.to_s] = nested.is_a?(Hash) ? stringify_hash(nested) : nested
        end
      end

      def integer_from(payload, *keys)
        value = keys.lazy.map { |key| payload[key] }.find { |candidate| !candidate.nil? }
        return nil if value.nil?

        Integer(value)
      rescue ArgumentError, TypeError
        nil
      end
    end
  end
end
