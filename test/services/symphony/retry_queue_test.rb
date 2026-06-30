require "test_helper"

class Symphony::RetryQueueTest < ActiveSupport::TestCase
  test "schedules failure retries with exponential backoff capped by max" do
    now = Time.zone.parse("2026-06-23 00:00:00")
    queue = Symphony::RetryQueue.new(max_backoff_ms: 15_000)

    queue.schedule(issue: issue("SYM-1"), attempt: 2, failures: 1, reason: :failure, now: now)
    assert_equal now + 10.seconds, queue.entry_for("SYM-1").due_at

    queue.schedule(issue: issue("SYM-2"), attempt: 3, failures: 2, reason: :failure, now: now)
    assert_equal now + 15.seconds, queue.entry_for("SYM-2").due_at
  end

  test "returns due entries deterministically" do
    now = Time.zone.parse("2026-06-23 00:00:00")
    queue = Symphony::RetryQueue.new(max_backoff_ms: 300_000)
    queue.schedule(issue: issue("SYM-2"), attempt: 2, failures: 1, reason: :failure, now: now)
    queue.schedule(issue: issue("SYM-1"), attempt: 2, failures: 1, reason: :failure, now: now)

    assert_equal [], queue.due(now: now + 9.seconds)
    assert_equal %w[SYM-1 SYM-2], queue.due(now: now + 10.seconds).map { |entry| entry.issue.identifier }
  end

  test "does not schedule new entries past max size" do
    now = Time.zone.parse("2026-06-23 00:00:00")
    queue = Symphony::RetryQueue.new(max_backoff_ms: 300_000, max_size: 1)

    assert queue.schedule(issue: issue("SYM-1"), attempt: 2, failures: 1, reason: :failure, now: now)
    assert_nil queue.schedule(issue: issue("SYM-2"), attempt: 2, failures: 1, reason: :failure, now: now)
    assert_equal 1, queue.size
    assert_equal 0, queue.remaining_slots
  end

  private

  def issue(identifier)
    symphony_issue(
      id: identifier,
      identifier: identifier,
      title: identifier
    )
  end
end
