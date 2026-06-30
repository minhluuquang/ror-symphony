require "test_helper"

class Symphony::PollCycleTest < ActiveSupport::TestCase
  test "reconciles terminal running issues and invokes cleanup handler" do
    now = Time.zone.parse("2026-06-23 00:00:00")
    state = Symphony::RuntimeState.new(
      retry_queue: Symphony::RetryQueue.new(max_backoff_ms: 300_000),
      max_attempts: 3
    )
    running_issue = issue("SYM-1", state: "Todo")
    terminal_issue = issue("SYM-1", state: "Done")
    cleanup = CleanupHandler.new

    state.claim_issue(running_issue, attempt: 1, now: now)
    cycle = Symphony::PollCycle.new(
      state: state,
      tracker: StaticTracker.new([ terminal_issue ]),
      selector: Symphony::IssueSelector.new(active_states: [ "Todo" ], terminal_states: [ "Done" ]),
      agent_runner: NoopAgent.new,
      settings: settings,
      cleanup_handler: cleanup
    )

    snapshot = cycle.run(now: now)

    assert_equal [ "SYM-1" ], cleanup.cleaned
    issue_snapshot = snapshot.issues.find { |entry| entry[:issue].id == "SYM-1" }
    assert_equal "released", issue_snapshot[:runtime_status]
    assert_includes snapshot.events.map { |event| event[:event_type] }, "issue.cleanup.completed"
  end

  private

  def settings
    Symphony::ConfigResolver.new(
      "tracker" => {
        "project_slug" => "ops",
        "active_states" => [ "Todo" ],
        "terminal_states" => [ "Done" ]
      },
      "agent" => {
        "max_concurrent_agents" => 1
      }
    ).resolve
  end

  def issue(identifier, state:)
    symphony_issue(
      id: identifier,
      identifier: identifier,
      title: identifier,
      state: state
    )
  end

  class NoopAgent
    def run(issue:, attempt:, now: Time.current)
      raise "noop agent should not run for reconciliation-only test"
    end
  end

  class StaticTracker
    def initialize(issues)
      @issues = issues
    end

    def candidates
      @issues
    end

    def states_by_ids(ids)
      @issues.index_by(&:id).slice(*ids).transform_values(&:state)
    end
  end

  class CleanupHandler
    attr_reader :cleaned

    def initialize
      @cleaned = []
    end

    def cleanup(issue)
      @cleaned << issue.identifier
    end
  end
end
