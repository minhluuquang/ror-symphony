ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

module ActiveSupport
  class TestCase
    SymphonyAgentResult = Struct.new(
      :outcome,
      :issue,
      :attempt,
      :session_id,
      :started_at,
      :events,
      :input_tokens,
      :output_tokens,
      :error,
      keyword_init: true
    )

    # Run tests in parallel with specified workers
    parallelize(workers: 1)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    def symphony_issue(**attrs)
      defaults = {
        id: "issue-1",
        identifier: "SYM-1",
        title: "Test",
        state: "Todo",
        state_type: "started",
        labels: [],
        priority: 1,
        created_at: Time.zone.parse("2026-06-23 00:00:00"),
        updated_at: Time.zone.parse("2026-06-23 00:00:00"),
        description: "",
        url: "https://linear.app/example/issue/SYM-1",
        branch_name: "sym-1",
        blockers: [],
        assignee: {},
        project: { "slug" => "ops" },
        raw: {}
      }

      Symphony::Trackers::LinearTracker::Issue.new(**defaults.merge(attrs))
    end

    def symphony_agent_result(issue:, attempt:, outcome: "success", error: nil, events: [])
      SymphonyAgentResult.new(
        outcome: outcome,
        issue: issue,
        attempt: attempt,
        session_id: "#{issue.identifier.downcase}-attempt-#{attempt}",
        started_at: Time.current,
        events: events,
        input_tokens: 1,
        output_tokens: 1,
        error: error || (outcome == "success" ? nil : outcome)
      )
    end
  end
end
