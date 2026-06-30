require "test_helper"

class Symphony::Agents::RateLimitTrackerTest < ActiveSupport::TestCase
  test "records latest named rate limit snapshots" do
    tracker = Symphony::Agents::RateLimitTracker.new
    occurred_at = Time.zone.parse("2026-06-23 00:00:00")

    tracker.record_event(
      event(
        "codex.rate_limit.updated",
        {
          "rate_limits" => {
            "requests" => {
              "limit" => "100",
              "remaining" => "42",
              "reset_at" => "2026-06-23T01:00:00Z"
            }
          }
        },
        occurred_at
      )
    )

    snapshot = tracker.to_h
    assert_equal "2026-06-23T00:00:00Z", snapshot[:updated_at]
    assert_equal 100, snapshot[:limits]["requests"][:limit]
    assert_equal 42, snapshot[:limits]["requests"][:remaining]
    assert_equal "2026-06-23T01:00:00Z", snapshot[:limits]["requests"][:reset_at]
  end

  private

  def event(event_type, payload, occurred_at)
    {
      event_type: event_type,
      payload: payload,
      occurred_at: occurred_at
    }
  end
end
