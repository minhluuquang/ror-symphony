require "time"

module Symphony
  module Agents
    class RateLimitTracker
      Snapshot = Struct.new(:name, :limit, :remaining, :used, :reset_at, :raw, keyword_init: true) do
        def to_h
          {
            name: name,
            limit: limit,
            remaining: remaining,
            used: used,
            reset_at: reset_at&.iso8601,
            raw: raw
          }.compact
        end
      end

      attr_reader :updated_at

      def initialize
        @snapshots = {}
        @updated_at = nil
      end

      def record_event(event)
        entries = entries_from(event)
        return if entries.empty?

        entries.each do |entry|
          snapshot = normalize(entry)
          @snapshots[snapshot.name] = snapshot
        end
        @updated_at = event[:occurred_at] || event["occurred_at"] || Time.current
      end

      def to_h
        {
          updated_at: updated_at&.iso8601,
          limits: @snapshots.transform_values(&:to_h)
        }.compact
      end

      private

      def entries_from(event)
        payload = stringify_hash(event[:payload] || event["payload"] || {})
        return [] unless payload.is_a?(Hash)

        source = payload["rate_limits"] || payload["rate_limit"] || payload["limits"]
        source ||= payload if rate_limit_event?(event)

        case source
        when Array
          source.select { |entry| entry.is_a?(Hash) }
        when Hash
          hash_entries(source)
        else
          []
        end
      end

      def hash_entries(source)
        source = stringify_hash(source)
        if rate_limit_payload?(source)
          [ source ]
        else
          source.map do |name, value|
            next unless value.is_a?(Hash)

            value.merge("name" => value["name"] || name.to_s)
          end.compact
        end
      end

      def rate_limit_event?(event)
        event_type = event[:event_type] || event["event_type"]
        event_type.to_s.include?("rate_limit")
      end

      def rate_limit_payload?(payload)
        %w[limit remaining reset_at reset_after_seconds used].any? { |key| payload.key?(key) }
      end

      def normalize(payload)
        payload = stringify_hash(payload)
        Snapshot.new(
          name: payload["name"] || payload["scope"] || payload["bucket"] || "default",
          limit: integer(payload["limit"]),
          remaining: integer(payload["remaining"]),
          used: integer(payload["used"]),
          reset_at: parse_time(payload["reset_at"] || payload["reset_time"] || payload["resets_at"]),
          raw: payload
        )
      end

      def stringify_hash(value)
        return value unless value.respond_to?(:to_h)

        value.to_h.each_with_object({}) do |(key, nested), result|
          result[key.to_s] = nested.is_a?(Hash) ? stringify_hash(nested) : nested
        end
      end

      def integer(value)
        return nil if value.nil?

        Integer(value)
      rescue ArgumentError, TypeError
        nil
      end

      def parse_time(value)
        case value
        when Time
          value
        when Integer, Float
          Time.at(value)
        when String
          Time.iso8601(value)
        end
      rescue ArgumentError
        nil
      end
    end
  end
end
