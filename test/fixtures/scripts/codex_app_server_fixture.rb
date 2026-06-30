#!/usr/bin/env ruby

require "json"

STDOUT.sync = true

STDIN.each_line do |line|
  request = JSON.parse(line)

  case request.fetch("method")
  when "initialize"
    puts JSON.generate(
      jsonrpc: "2.0",
      id: request.fetch("id"),
      result: { session_id: "fixture-session" }
    )
  when "thread/start"
    puts JSON.generate(
      jsonrpc: "2.0",
      id: request.fetch("id"),
      result: { thread_id: "fixture-thread" }
    )
  when "turn/start"
    puts JSON.generate(
      jsonrpc: "2.0",
      id: request.fetch("id"),
      result: { turn_id: "fixture-turn" }
    )
    puts JSON.generate(
      jsonrpc: "2.0",
      method: "event",
      params: {
        type: "turn_started",
        session_id: "fixture-session",
        thread_id: "fixture-thread",
        turn_id: "fixture-turn"
      }
    )
    puts JSON.generate(
      jsonrpc: "2.0",
      method: "event",
      params: {
        type: "token_usage",
        usage: {
          input_tokens: 13,
          output_tokens: 8
        }
      }
    )
    puts JSON.generate(
      jsonrpc: "2.0",
      method: "event",
      params: {
        type: "rate_limit",
        rate_limit: {
          name: "requests",
          limit: 100,
          remaining: 99,
          reset_at: "2026-06-23T00:00:00Z"
        }
      }
    )
    puts JSON.generate(
      jsonrpc: "2.0",
      method: "event",
      params: {
        type: "turn_completed",
        session_id: "fixture-session",
        thread_id: "fixture-thread",
        turn_id: "fixture-turn"
      }
    )
  else
    puts JSON.generate(
      jsonrpc: "2.0",
      id: request.fetch("id"),
      error: { code: -32601, message: "unknown method" }
    )
  end
end
