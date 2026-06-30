require "test_helper"

class Symphony::IssueSelectorTest < ActiveSupport::TestCase
  test "sorts candidates by priority created time and identifier" do
    state = runtime_state
    selector = selector_for
    selected = selector.select(candidates: [
      issue(id: "b", identifier: "SYM-2", priority: 2, created_at: Time.zone.parse("2026-06-23 00:00:00")),
      issue(id: "a", identifier: "SYM-1", priority: 1, created_at: Time.zone.parse("2026-06-23 00:01:00")),
      issue(id: "c", identifier: "SYM-0", priority: 1, created_at: Time.zone.parse("2026-06-23 00:00:00"))
    ], runtime_state: state, capacity: 3)

    assert_equal %w[SYM-0 SYM-1 SYM-2], selected.map(&:identifier)
  end

  test "does not redispatch running retrying blocked or completed issues" do
    state = runtime_state
    running = issue(id: "running", identifier: "SYM-RUN")
    retrying = issue(id: "retrying", identifier: "SYM-RET")
    blocked = issue(id: "blocked", identifier: "SYM-BLK")
    completed = issue(id: "completed", identifier: "SYM-DONE")
    available = issue(id: "available", identifier: "SYM-OK")
    result = result_for(running, 1)

    state.claim_issue(running, attempt: 1)
    state.retry_issue(retrying, result_for(retrying, 1))
    state.block_issue(blocked, result_for(blocked, 1))
    state.complete_issue(completed, result_for(completed, 1))

    selected = selector_for.select(candidates: [ running, retrying, blocked, completed, available ], runtime_state: state, capacity: 5)

    assert_equal [ "SYM-OK" ], selected.map(&:identifier)
  end

  test "honors per-state running slot limits" do
    state = runtime_state
    state.claim_issue(issue(id: "running", identifier: "SYM-RUN", state: "Todo"), attempt: 1)
    selector = Symphony::IssueSelector.new(
      active_states: [ "Todo", "In Progress" ],
      terminal_states: [ "Done" ],
      state_concurrency_limits: { "Todo" => 1 }
    )

    selected = selector.select(
      candidates: [
        issue(id: "todo", identifier: "SYM-TODO", state: "Todo"),
        issue(id: "progress", identifier: "SYM-PROG", state: "In Progress")
      ],
      runtime_state: state,
      capacity: 2
    )

    assert_equal [ "SYM-PROG" ], selected.map(&:identifier)
  end

  private

  def selector_for
    Symphony::IssueSelector.new(active_states: [ "Todo" ], terminal_states: [ "Done" ])
  end

  def runtime_state
    Symphony::RuntimeState.new(retry_queue: Symphony::RetryQueue.new(max_backoff_ms: 300_000))
  end

  def issue(**attrs)
    symphony_issue(**{
      id: "issue-1",
      identifier: "SYM-1",
      title: "Test",
      state: "Todo",
      labels: [],
      priority: 1,
      created_at: Time.zone.parse("2026-06-23 00:00:00"),
      description: ""
    }.merge(attrs))
  end

  def result_for(issue, attempt)
    symphony_agent_result(issue: issue, attempt: attempt)
  end
end
