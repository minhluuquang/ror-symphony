require "test_helper"
require "rbconfig"

class Symphony::Agents::CodexAppServerClientTest < ActiveSupport::TestCase
  test "runs a turn through the app-server fixture over stdio" do
    client = Symphony::Agents::CodexAppServerClient.new(
      command: [ RbConfig.ruby, Rails.root.join("test/fixtures/scripts/codex_app_server_fixture.rb").to_s ],
      read_timeout: 1,
      turn_timeout: 5
    )

    result = client.run_turn(prompt: "Fix SYM-1", workspace_path: "/tmp/symphony/SYM-1")

    assert_equal "success", result.outcome
    assert_equal "fixture-session", result.session_id
    assert_equal "fixture-thread", result.thread_id
    assert_equal "fixture-turn", result.turn_id
    assert_equal 13, result.input_tokens
    assert_equal 8, result.output_tokens
    assert_equal 21, result.total_tokens
    assert_equal 99, result.rate_limits[:limits]["requests"][:remaining]
  ensure
    client&.close
  end

  test "uses default command and writes initialize thread and turn requests" do
    process = FakeProcess.new(lines: successful_lines)
    captured_command = nil
    client = build_client(process: process, process_factory: ->(command) {
      captured_command = command
      process
    })

    result = client.run_turn(prompt: "Fix it", workspace_path: "/workspace/SYM-1")
    requests = process.stdin.requests

    assert_equal Symphony::Agents::CodexAppServerClient::DEFAULT_COMMAND, captured_command
    assert_equal "success", result.outcome
    assert_equal [ "initialize", "thread/start", "turn/start" ], requests.map { |request| request["method"] }
    assert_equal "/workspace/SYM-1", requests.second["params"]["workspace_path"]
    assert_equal "thread-1", requests.third["params"]["thread_id"]
    assert_equal "Fix it", requests.third["params"]["prompt"]
  end

  test "records malformed stream lines and continues until completion" do
    process = FakeProcess.new(
      lines: protocol_start_lines + [
        "not-json",
        event(type: "turn_completed", session_id: "session-1", thread_id: "thread-1", turn_id: "turn-1")
      ]
    )
    client = build_client(process: process)

    result = client.run_turn(prompt: "Fix it")

    assert_equal "success", result.outcome
    assert_includes result.events.map { |entry| entry[:event_type] }, "codex.protocol.malformed_line"
  end

  test "returns failure outcome from terminal failure events" do
    process = FakeProcess.new(
      lines: protocol_start_lines + [
        event(type: "turn_failed", session_id: "session-1", thread_id: "thread-1", turn_id: "turn-1", error: { message: "boom" })
      ]
    )
    client = build_client(process: process)

    result = client.run_turn(prompt: "Fix it")

    assert_equal "failure", result.outcome
    assert_equal "boom", result.error
  end

  test "returns cancellation outcome from terminal cancellation events" do
    process = FakeProcess.new(
      lines: protocol_start_lines + [
        event(type: "turn_cancelled", session_id: "session-1", thread_id: "thread-1", turn_id: "turn-1", reason: "operator cancelled")
      ]
    )
    client = build_client(process: process)

    result = client.run_turn(prompt: "Fix it")

    assert_equal "cancelled", result.outcome
    assert_equal "operator cancelled", result.error
  end

  test "raises RPC errors from app-server responses" do
    process = FakeProcess.new(lines: [
      JSON.generate(jsonrpc: "2.0", id: 1, error: { code: -32_000, message: "unauthorized" })
    ])
    client = build_client(process: process)

    error = assert_raises(Symphony::Agents::CodexAppServerClient::RpcError) do
      client.initialize_session
    end

    assert_equal(-32_000, error.code)
    assert_equal "unauthorized", error.message
  end

  test "raises read timeout while waiting for app-server output" do
    process = FakeProcess.new(lines: [], alive: true)
    client = build_client(process: process, read_timeout: 0.01)

    assert_raises(Symphony::Agents::CodexAppServerClient::ReadTimeoutError) do
      client.initialize_session
    end
  end

  test "raises turn timeout while waiting for terminal event" do
    process = FakeProcess.new(lines: protocol_start_lines)
    clock_values = [ 0, 0, 11 ]
    client = build_client(
      process: process,
      read_timeout: 5,
      turn_timeout: 10,
      clock: -> { clock_values.shift || 11 }
    )

    assert_raises(Symphony::Agents::CodexAppServerClient::TurnTimeoutError) do
      client.run_turn(prompt: "Fix it")
    end
  end

  test "raises process exit when app-server exits before a response" do
    process = FakeProcess.new(lines: [], alive: false, exitstatus: 9, error_message: "crashed")
    client = build_client(process: process)

    error = assert_raises(Symphony::Agents::CodexAppServerClient::ProcessExitedError) do
      client.initialize_session
    end

    assert_match "status=9", error.message
    assert_match "crashed", error.message
  end

  private

  class FakeStdin
    attr_reader :writes

    def initialize
      @writes = []
    end

    def write(text)
      @writes << text
    end

    def flush
    end

    def requests
      writes.join.each_line.map { |line| JSON.parse(line) }
    end
  end

  class FakeStdout
    def initialize(lines)
      @lines = lines.map { |line| line.end_with?("\n") ? line : "#{line}\n" }
    end

    def wait_readable(_timeout)
      @lines.any?
    end

    def gets
      @lines.shift
    end
  end

  class FakeProcess
    attr_reader :stdin, :stdout, :exitstatus, :error_message

    def initialize(lines:, alive: true, exitstatus: nil, error_message: nil)
      @stdin = FakeStdin.new
      @stdout = FakeStdout.new(lines)
      @alive = alive
      @exitstatus = exitstatus
      @error_message = error_message
    end

    def alive?
      @alive
    end

    def close
      @alive = false
    end
  end

  def build_client(process:, process_factory: ->(_command) { process }, read_timeout: 1, turn_timeout: 30, clock: nil)
    Symphony::Agents::CodexAppServerClient.new(
      process_factory: process_factory,
      read_timeout: read_timeout,
      turn_timeout: turn_timeout,
      clock: clock,
      wall_clock: -> { Time.zone.parse("2026-06-23 00:00:00") }
    )
  end

  def successful_lines
    protocol_start_lines + [
      event(type: "turn_started", session_id: "session-1", thread_id: "thread-1", turn_id: "turn-1"),
      event(type: "token_usage", usage: { input_tokens: 6, output_tokens: 3 }),
      event(type: "rate_limit", rate_limit: { name: "requests", limit: 100, remaining: 90, reset_at: "2026-06-23T00:00:00Z" }),
      event(type: "turn_completed", session_id: "session-1", thread_id: "thread-1", turn_id: "turn-1")
    ]
  end

  def protocol_start_lines
    [
      response(1, session_id: "session-1"),
      response(2, thread_id: "thread-1"),
      response(3, turn_id: "turn-1")
    ]
  end

  def response(id, **result)
    JSON.generate(jsonrpc: "2.0", id: id, result: result)
  end

  def event(**params)
    JSON.generate(jsonrpc: "2.0", method: "event", params: params)
  end
end
