require "test_helper"

class Symphony::OrchestratorTest < ActiveSupport::TestCase
  Result = Struct.new(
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

  setup do
    OrchestratorEvent.delete_all
    SessionMirror.delete_all
    IssueMirror.delete_all
    OrchestratorCommand.delete_all
    OrchestratorRun.delete_all
  end

  test "one tick mirrors issue transitions without fake runtime fallback" do
    now = Time.zone.parse("2026-06-23 00:00:00")
    orchestrator = build_orchestrator(
      issues: [
        issue("SYM-1"),
        issue("SYM-2"),
        issue("SYM-3")
      ],
      outcomes: {
        "SYM-1" => [ "success" ],
        "SYM-2" => [ "failure", "success" ],
        "SYM-3" => [ "blocked" ]
      }
    )

    orchestrator.tick(now: now, force: true)

    assert_equal "running", OrchestratorRun.first.status
    assert_equal 3, IssueMirror.count
    assert_equal "completed", IssueMirror.find_by!(identifier: "SYM-1").runtime_status
    assert_equal "retrying", IssueMirror.find_by!(identifier: "SYM-2").runtime_status
    assert_equal "blocked", IssueMirror.find_by!(identifier: "SYM-3").runtime_status
    assert OrchestratorEvent.where(event_type: "issue.retrying").exists?
  end

  test "retrying issue completes after retry delay" do
    now = Time.zone.parse("2026-06-23 00:00:00")
    orchestrator = build_orchestrator(
      issues: [ issue("SYM-2") ],
      outcomes: { "SYM-2" => [ "failure", "success" ] }
    )

    orchestrator.tick(now: now, force: true)
    orchestrator.tick(now: now + 11.seconds, force: true)

    assert_equal "completed", IssueMirror.find_by!(identifier: "SYM-2").runtime_status
  end

  test "refresh command moves to completed" do
    orchestrator = build_orchestrator(issues: [])
    command = OrchestratorCommand.create!(command_type: "refresh")

    orchestrator.tick(force: false)

    assert_equal "completed", command.reload.status
  end

  private

  def build_orchestrator(issues:, outcomes: {})
    settings = Symphony::ConfigResolver.new(
      "tracker" => {
        "project_slug" => "ops",
        "active_states" => [ "Todo" ],
        "terminal_states" => [ "Done" ]
      },
      "agent" => {
        "max_concurrent_agents" => 3
      }
    ).resolve
    run = OrchestratorRun.create!(
      status: "starting",
      started_at: Time.current,
      last_heartbeat_at: Time.current,
      config_snapshot: settings.to_h
    )
    retry_queue = Symphony::RetryQueue.new(max_backoff_ms: settings.max_retry_backoff_ms, max_size: settings.max_retry_queue_size)
    state = Symphony::RuntimeState.new(retry_queue: retry_queue, max_attempts: settings.max_attempts)
    tracker = StaticTracker.new(issues)
    selector = Symphony::IssueSelector.new(
      active_states: settings.active_states,
      terminal_states: settings.terminal_states,
      required_labels: settings.required_labels,
      state_concurrency_limits: settings.state_concurrency_limits
    )
    poll_cycle = Symphony::PollCycle.new(
      state: state,
      tracker: tracker,
      selector: selector,
      agent_runner: ScriptedAgent.new(outcomes: outcomes),
      settings: settings
    )

    Symphony::Orchestrator.new(
      settings: settings,
      state: state,
      poll_cycle: poll_cycle,
      inbox: Symphony::CommandInbox.new(orchestrator_run: run),
      mirror_writer: Symphony::MirrorWriter.new(orchestrator_run: run, settings: settings)
    )
  end

  def issue(identifier, state: "Todo")
    Symphony::Trackers::LinearTracker::Issue.new(
      id: identifier,
      identifier: identifier,
      title: identifier,
      state: state,
      state_type: "started",
      labels: [],
      priority: 1,
      created_at: Time.current,
      updated_at: Time.current,
      description: "",
      url: "https://linear.app/example/issue/#{identifier}",
      branch_name: identifier.downcase,
      blockers: [],
      assignee: {},
      project: { "slug" => "ops" },
      raw: {}
    )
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

  class ScriptedAgent
    def initialize(outcomes:)
      @outcomes = outcomes
    end

    def run(issue:, attempt:, now: Time.current)
      outcome = Array(@outcomes.fetch(issue.identifier, [ "success" ]))[attempt - 1] || "success"
      Result.new(
        outcome: outcome,
        issue: issue,
        attempt: attempt,
        session_id: "#{issue.identifier.downcase}-attempt-#{attempt}",
        started_at: now,
        events: [
          {
            event_type: "codex.turn.#{outcome}",
            issue_id: issue.id,
            issue_identifier: issue.identifier,
            session_id: "#{issue.identifier.downcase}-attempt-#{attempt}",
            payload: { attempt: attempt },
            occurred_at: now
          }
        ],
        input_tokens: 1,
        output_tokens: 1,
        error: outcome == "success" ? nil : "scripted #{outcome}"
      )
    end
  end
end
