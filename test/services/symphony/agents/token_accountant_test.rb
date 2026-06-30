require "test_helper"

class Symphony::Agents::TokenAccountantTest < ActiveSupport::TestCase
  test "adds delta token usage from events" do
    accountant = Symphony::Agents::TokenAccountant.new

    accountant.record_event(event("codex.tokens.used", "usage" => { "input_tokens" => 10, "output_tokens" => 4 }))
    accountant.record_event(event("codex.turn.completed", "usage" => { "prompt_tokens" => 2, "completion_tokens" => 1 }))

    assert_equal({ input_tokens: 12, output_tokens: 5, total_tokens: 17 }, accountant.to_h)
  end

  test "keeps the largest cumulative snapshot" do
    accountant = Symphony::Agents::TokenAccountant.new

    accountant.record_event(event("codex.tokens.used", "usage" => { "input_tokens" => 5, "output_tokens" => 1, "snapshot" => true }))
    accountant.record_event(event("codex.tokens.used", "usage" => { "input_tokens" => 3, "output_tokens" => 8, "snapshot" => true }))

    assert_equal({ input_tokens: 5, output_tokens: 8, total_tokens: 11 }, accountant.to_h)
  end

  private

  def event(event_type, payload)
    {
      event_type: event_type,
      payload: payload,
      occurred_at: Time.current
    }
  end
end
