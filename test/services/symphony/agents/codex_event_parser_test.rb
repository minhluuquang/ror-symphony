require "test_helper"

class Symphony::Agents::CodexEventParserTest < ActiveSupport::TestCase
  test "parses JSON-RPC responses" do
    result = parser.parse_line(%({"jsonrpc":"2.0","id":1,"result":{"session_id":"s1"}}))

    assert_equal :response, result.kind
    assert_equal 1, result.message["id"]
  end

  test "normalizes terminal turn notifications" do
    result = parser.parse_line(%({"jsonrpc":"2.0","method":"event","params":{"type":"turn_completed","turn_id":"t1"}}))

    assert_equal :notification, result.kind
    assert_equal "codex.turn.completed", result.event[:event_type]
    assert_equal "success", result.terminal_outcome
  end

  test "converts malformed JSON into a protocol event" do
    result = parser.parse_line("not-json")

    assert_equal :malformed, result.kind
    assert_equal "codex.protocol.malformed_line", result.event[:event_type]
    assert_match "not-json", result.event[:payload][:line]
  end

  private

  def parser
    Symphony::Agents::CodexEventParser.new
  end
end
