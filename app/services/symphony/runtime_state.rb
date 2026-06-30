module Symphony
  class RuntimeState
    Release = Struct.new(:issue, :previous_status, :reason, :released_at, keyword_init: true)

    attr_reader :retry_queue, :last_polled_at

    def initialize(retry_queue:, max_attempts: nil)
      @retry_queue = retry_queue
      @max_attempts = max_attempts&.to_i
      @running = {}
      @blocked = {}
      @completed = {}
      @failed = {}
      @released = {}
      @sessions = {}
      @attempts = Hash.new(0)
      @events = []
      @token_accountant = Agents::TokenAccountant.new
      @rate_limit_tracker = Agents::RateLimitTracker.new
      @last_polled_at = nil
    end

    def dispatchable?(issue_id)
      !running?(issue_id) &&
        !retrying?(issue_id) &&
        !blocked?(issue_id) &&
        !completed?(issue_id) &&
        !failed?(issue_id) &&
        !released?(issue_id)
    end

    def running?(issue_id)
      @running.key?(issue_id)
    end

    def retrying?(issue_id)
      @retry_queue.retrying?(issue_id)
    end

    def blocked?(issue_id)
      @blocked.key?(issue_id)
    end

    def completed?(issue_id)
      @completed.key?(issue_id)
    end

    def failed?(issue_id)
      @failed.key?(issue_id)
    end

    def released?(issue_id)
      @released.key?(issue_id)
    end

    def running_count
      @running.size
    end

    def running_count_for_state(state)
      @running.values.count { |entry| entry[:issue].state == state }
    end

    def tracked_issue_ids
      (
        @running.keys +
        @blocked.keys +
        @completed.keys +
        @failed.keys +
        @released.keys +
        @retry_queue.snapshot.map { |entry| entry[:issue_id] || entry["issue_id"] }
      ).uniq
    end

    def next_attempt(issue)
      @attempts[issue.id] += 1
    end

    def claim_issue(issue, attempt:, now: Time.current)
      @running[issue.id] = { issue: issue, attempt: attempt, started_at: now }
      add_event("issue.claimed", issue: issue, payload: { attempt: attempt }, occurred_at: now)
    end

    def record_agent_events(events)
      Array(events).each do |event|
        @token_accountant.record_event(event)
        @rate_limit_tracker.record_event(event)
        @events << event
      end
    end

    def complete_issue(issue, result, now: Time.current)
      @running.delete(issue.id)
      @completed[issue.id] = { issue: issue, completed_at: now, attempt: result.attempt }
      record_session(result, "completed", now)
      add_event("issue.completed", issue: issue, session_id: result.session_id, payload: { attempt: result.attempt }, occurred_at: now)
    end

    def retry_issue(issue, result, now: Time.current)
      @running.delete(issue.id)
      record_session(result, "failed", now)

      if retry_exhausted?(result.attempt)
        fail_issue(issue, result, reason: "retry_exhausted", now: now)
        return
      end

      entry = @retry_queue.schedule(issue: issue, attempt: result.attempt + 1, failures: result.attempt, reason: :failure, now: now)
      if entry
        add_event("issue.retrying", issue: issue, session_id: result.session_id, payload: entry.to_h, occurred_at: now)
      else
        fail_issue(issue, result, reason: "retry_queue_full", now: now)
      end
    end

    def block_issue(issue, result, now: Time.current)
      @running.delete(issue.id)
      @blocked[issue.id] = { issue: issue, blocked_at: now, attempt: result.attempt, reason: result.error }
      record_session(result, "blocked", now)
      add_event("issue.blocked", issue: issue, session_id: result.session_id, payload: { attempt: result.attempt, reason: result.error }, occurred_at: now)
    end

    def release_due_retries(now: Time.current)
      @retry_queue.due(now: now).map do |entry|
        @retry_queue.delete(entry.issue.id)
        add_event("retry.released", issue: entry.issue, payload: entry.to_h, occurred_at: now)
        entry.issue
      end
    end

    def reconcile!(issues:, active_states:, terminal_states:, states_by_ids: {}, now: Time.current)
      issue_by_id = issues.index_by(&:id)
      states_by_ids = states_by_ids.to_h.stringify_keys

      clear_released_for_active_issues(issue_by_id, active_states, terminal_states, now)

      tracked_issue_ids.filter_map do |issue_id|
        issue = issue_by_id[issue_id] || stored_issue_for(issue_id)
        state = issue_by_id[issue_id]&.state || states_by_ids[issue_id] || issue&.state
        next if issue.blank? || state.blank?

        if terminal_states.include?(state)
          release_issue(issue, previous_status: runtime_status_for(issue_id), reason: "terminal_state", now: now)
        elsif !active_states.include?(state)
          release_issue(issue, previous_status: runtime_status_for(issue_id), reason: "non_active_state", now: now)
        end
      end
    end

    def record_cleanup(release, status:, error: nil, now: Time.current)
      payload = {
        previous_status: release.previous_status,
        reason: release.reason,
        cleanup_status: status
      }
      payload[:error] = error if error.present?

      add_event("issue.cleanup.#{status}", issue: release.issue, payload: payload, occurred_at: now)
    end

    def mark_polled!(at: Time.current)
      @last_polled_at = at
    end

    def runtime_status_for(issue_id)
      return "running" if running?(issue_id)
      return "retrying" if retrying?(issue_id)
      return "blocked" if blocked?(issue_id)
      return "completed" if completed?(issue_id)
      return "failed" if failed?(issue_id)
      return "released" if released?(issue_id)

      "unclaimed"
    end

    def runtime_payload_for(issue_id)
      if (entry = @retry_queue.entry_for(issue_id))
        { retry: entry.to_h }
      elsif (running = @running[issue_id])
        { attempt: running[:attempt], started_at: running[:started_at]&.iso8601 }
      elsif (blocked = @blocked[issue_id])
        { attempt: blocked[:attempt], blocked_at: blocked[:blocked_at]&.iso8601, reason: blocked[:reason] }
      elsif (completed = @completed[issue_id])
        { attempt: completed[:attempt], completed_at: completed[:completed_at]&.iso8601 }
      elsif (failed = @failed[issue_id])
        { attempt: failed[:attempt], failed_at: failed[:failed_at]&.iso8601, reason: failed[:reason], error: failed[:error] }.compact
      elsif (released = @released[issue_id])
        {
          released_at: released[:released_at]&.iso8601,
          previous_status: released[:previous_status],
          reason: released[:reason],
          cleanup_required: true
        }
      else
        {}
      end
    end

    def sessions_snapshot
      @sessions.values
    end

    def drain_events
      @events.tap { @events = [] }
    end

    private

    def retry_exhausted?(attempt)
      @max_attempts.present? && attempt.to_i >= @max_attempts
    end

    def retry_payload(issue)
      entry = @retry_queue.entry_for(issue.id)
      entry ? entry.to_h : {}
    end

    def fail_issue(issue, result, reason:, now:)
      @failed[issue.id] = {
        issue: issue,
        attempt: result.attempt,
        failed_at: now,
        reason: reason,
        error: result.error
      }
      add_event("issue.failed", issue: issue, session_id: result.session_id, payload: { attempt: result.attempt, reason: reason, error: result.error }.compact, occurred_at: now)
    end

    def release_issue(issue, previous_status:, reason:, now:)
      return if previous_status == "unclaimed"
      return if released?(issue.id) && @released.dig(issue.id, :reason) == reason

      @running.delete(issue.id)
      @blocked.delete(issue.id)
      @completed.delete(issue.id)
      @failed.delete(issue.id)
      @retry_queue.delete(issue.id)
      @attempts.delete(issue.id)
      @released[issue.id] = {
        issue: issue,
        previous_status: previous_status,
        reason: reason,
        released_at: now
      }
      add_event("issue.released", issue: issue, payload: { previous_status: previous_status, reason: reason, cleanup_required: true }, occurred_at: now)

      Release.new(issue: issue, previous_status: previous_status, reason: reason, released_at: now)
    end

    def clear_released_for_active_issues(issue_by_id, active_states, terminal_states, now)
      issue_by_id.each_value do |issue|
        next unless released?(issue.id)
        next unless active_states.include?(issue.state)
        next if terminal_states.include?(issue.state)

        previous = @released.delete(issue.id)
        add_event("issue.release_cleared", issue: issue, payload: { previous_reason: previous[:reason] }, occurred_at: now)
      end
    end

    def stored_issue_for(issue_id)
      @running.dig(issue_id, :issue) ||
        @blocked.dig(issue_id, :issue) ||
        @completed.dig(issue_id, :issue) ||
        @failed.dig(issue_id, :issue) ||
        @released.dig(issue_id, :issue) ||
        @retry_queue.entry_for(issue_id)&.issue
    end

    def record_session(result, status, now)
      @sessions[result.session_id] = {
        session_id: result.session_id,
        issue_id: result.issue.id,
        issue_identifier: result.issue.identifier,
        status: status,
        attempt: result.attempt,
        input_tokens: result.input_tokens,
        output_tokens: result.output_tokens,
        total_tokens: result.input_tokens + result.output_tokens,
        started_at: result.started_at,
        ended_at: now,
        last_event: result.events.last || {},
        error: result.error
      }
    end

    def add_event(event_type, issue:, payload:, occurred_at:, session_id: nil)
      @events << {
        event_type: event_type,
        issue_id: issue.id,
        issue_identifier: issue.identifier,
        session_id: session_id,
        payload: payload,
        occurred_at: occurred_at
      }
    end
  end
end
