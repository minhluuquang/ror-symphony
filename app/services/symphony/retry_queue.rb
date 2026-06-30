module Symphony
  class RetryQueue
    Entry = Struct.new(:issue, :attempt, :failures, :reason, :due_at, keyword_init: true) do
      def to_h
        {
          issue_id: issue.id,
          identifier: issue.identifier,
          attempt: attempt,
          failures: failures,
          reason: reason,
          due_at: due_at&.iso8601
        }
      end
    end

    def initialize(max_backoff_ms:, max_size: nil)
      @max_backoff_ms = max_backoff_ms.to_i
      @max_size = max_size&.to_i
      @entries = {}
    end

    def schedule(issue:, attempt:, failures:, reason:, now: Time.current)
      return nil if full? && !@entries.key?(issue.id)

      @entries[issue.id] = Entry.new(
        issue: issue,
        attempt: attempt,
        failures: failures,
        reason: reason.to_s,
        due_at: now + delay_seconds(reason, failures)
      )
    end

    def due(now: Time.current)
      @entries.values
        .select { |entry| entry.due_at <= now }
        .sort_by { |entry| [ entry.due_at, entry.issue.identifier ] }
    end

    def delete(issue_id)
      @entries.delete(issue_id)
    end

    def retrying?(issue_id)
      @entries.key?(issue_id)
    end

    def entry_for(issue_id)
      @entries[issue_id]
    end

    def size
      @entries.size
    end

    def full?
      @max_size.present? && @entries.size >= @max_size
    end

    def remaining_slots
      return Float::INFINITY unless @max_size.present?

      [ @max_size - @entries.size, 0 ].max
    end

    def snapshot
      @entries.values.sort_by { |entry| [ entry.due_at, entry.issue.identifier ] }.map(&:to_h)
    end

    private

    def delay_seconds(reason, failures)
      delay_ms =
        if reason.to_s == "continuation"
          1_000
        else
          10_000 * (2 ** [ failures.to_i - 1, 0 ].max)
        end

      [ delay_ms, @max_backoff_ms ].min / 1000.0
    end
  end
end
