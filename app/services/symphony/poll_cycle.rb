module Symphony
  class PollCycle
    Snapshot = Struct.new(:issues, :sessions, :events, :at, keyword_init: true)

    def initialize(state:, tracker:, selector:, agent_runner:, settings:, cleanup_handler: nil)
      @state = state
      @tracker = tracker
      @selector = selector
      @agent_runner = agent_runner
      @settings = settings
      @cleanup_handler = cleanup_handler
    end

    def run(now: Time.current)
      candidates = @tracker.candidates
      releases = reconcile(candidates, now)
      run_cleanup_hooks(releases, now)
      @state.release_due_retries(now: now)
      capacity = @settings.max_concurrent_agents - @state.running_count
      selected = @selector.select(candidates: candidates, runtime_state: @state, capacity: capacity)

      selected.each { |issue| dispatch(issue, now) }
      @state.mark_polled!(at: now)

      snapshot((candidates + releases.map(&:issue)).uniq(&:id), now)
    end

    def snapshot(candidates = @tracker.candidates, now = Time.current)
      candidates ||= @tracker.candidates

      Snapshot.new(
        issues: candidates.map { |issue| issue_snapshot(issue) },
        sessions: @state.sessions_snapshot,
        events: @state.drain_events,
        at: now
      )
    end

    private

    def dispatch(issue, now)
      attempt = @state.next_attempt(issue)
      @state.claim_issue(issue, attempt: attempt, now: now)
      result = @agent_runner.run(issue: issue, attempt: attempt, now: now)
      @state.record_agent_events(result.events)

      case result.outcome
      when "success"
        @state.complete_issue(issue, result, now: now)
      when "blocked"
        @state.block_issue(issue, result, now: now)
      else
        @state.retry_issue(issue, result, now: now)
      end
    end

    def reconcile(candidates, now)
      tracked_issue_ids = @state.tracked_issue_ids
      states_by_ids =
        if tracked_issue_ids.any? && @tracker.respond_to?(:states_by_ids)
          @tracker.states_by_ids(tracked_issue_ids)
        else
          {}
        end

      @state.reconcile!(
        issues: candidates,
        states_by_ids: states_by_ids,
        active_states: @settings.active_states,
        terminal_states: @settings.terminal_states,
        now: now
      )
    end

    def run_cleanup_hooks(releases, now)
      return if @cleanup_handler.blank?

      releases.each do |release|
        @cleanup_handler.cleanup(release.issue)
        @state.record_cleanup(release, status: "completed", now: now)
      rescue StandardError => e
        @state.record_cleanup(release, status: "failed", error: e.message, now: now)
      end
    end

    def issue_snapshot(issue)
      {
        issue: issue,
        runtime_status: @state.runtime_status_for(issue.id),
        runtime_payload: @state.runtime_payload_for(issue.id)
      }
    end
  end
end
