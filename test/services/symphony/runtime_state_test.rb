require "test_helper"

class Symphony::RuntimeStateTest < ActiveSupport::TestCase
  test "marks issue failed when retry attempts are exhausted" do
    now = Time.zone.parse("2026-06-23 00:00:00")
    state = runtime_state(max_attempts: 1)
    item = issue("SYM-1")

    state.claim_issue(item, attempt: 1, now: now)
    state.retry_issue(item, result_for(item, attempt: 1), now: now)

    assert_equal "failed", state.runtime_status_for(item.id)
    assert_equal "retry_exhausted", state.runtime_payload_for(item.id)[:reason]
    assert_equal 0, state.retry_queue.size
    assert_equal [ "issue.claimed", "issue.failed" ], state.drain_events.map { |event| event[:event_type] }
  end

  test "marks issue failed when retry queue is full" do
    now = Time.zone.parse("2026-06-23 00:00:00")
    queue = Symphony::RetryQueue.new(max_backoff_ms: 300_000, max_size: 0)
    state = Symphony::RuntimeState.new(retry_queue: queue, max_attempts: 3)
    item = issue("SYM-1")

    state.claim_issue(item, attempt: 1, now: now)
    state.retry_issue(item, result_for(item, attempt: 1), now: now)

    assert_equal "failed", state.runtime_status_for(item.id)
    assert_equal "retry_queue_full", state.runtime_payload_for(item.id)[:reason]
  end

  test "releases blocked issue when tracker state becomes terminal" do
    now = Time.zone.parse("2026-06-23 00:00:00")
    state = runtime_state
    item = issue("SYM-1", state: "Todo")

    state.block_issue(item, result_for(item, attempt: 1), now: now)
    releases = state.reconcile!(
      issues: [ issue("SYM-1", state: "Done") ],
      active_states: [ "Todo" ],
      terminal_states: [ "Done" ],
      now: now
    )

    assert_equal 1, releases.size
    assert_equal "blocked", releases.first.previous_status
    assert_equal "released", state.runtime_status_for(item.id)
    assert_equal "terminal_state", state.runtime_payload_for(item.id)[:reason]
  end

  private

  def runtime_state(max_attempts: 3)
    Symphony::RuntimeState.new(
      retry_queue: Symphony::RetryQueue.new(max_backoff_ms: 300_000),
      max_attempts: max_attempts
    )
  end

  def issue(identifier, state: "Todo")
    symphony_issue(
      id: identifier,
      identifier: identifier,
      title: identifier,
      state: state
    )
  end

  def result_for(item, attempt:)
    symphony_agent_result(
      outcome: "failure",
      issue: item,
      attempt: attempt,
      error: "failed"
    )
  end
end
