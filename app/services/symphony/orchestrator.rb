require "socket"

module Symphony
  class Orchestrator
    def self.build
      workflow = WorkflowLoader.new.load
      settings = ConfigResolver.new(workflow.raw_config).resolve
      run = OrchestratorRun.create!(
        status: "starting",
        started_at: Time.current,
        last_heartbeat_at: Time.current,
        config_snapshot: settings.to_h,
        process_id: Process.pid,
        hostname: Socket.gethostname
      )

      retry_queue = RetryQueue.new(max_backoff_ms: settings.max_retry_backoff_ms, max_size: settings.max_retry_queue_size)
      state = RuntimeState.new(retry_queue: retry_queue, max_attempts: settings.max_attempts)
      tracker = build_tracker(settings)
      selector = IssueSelector.new(
        active_states: settings.active_states,
        terminal_states: settings.terminal_states,
        required_labels: settings.required_labels,
        state_concurrency_limits: settings.state_concurrency_limits
      )
      workspace_manager = build_workspace_manager(settings)
      agent_runner = build_agent_runner(settings, workflow.prompt_template, workspace_manager)
      poll_cycle = PollCycle.new(
        state: state,
        tracker: tracker,
        selector: selector,
        agent_runner: agent_runner,
        settings: settings,
        cleanup_handler: workspace_manager
      )
      inbox = CommandInbox.new(orchestrator_run: run)
      mirror_writer = MirrorWriter.new(orchestrator_run: run, settings: settings)

      new(settings: settings, state: state, poll_cycle: poll_cycle, inbox: inbox, mirror_writer: mirror_writer)
    end

    attr_reader :settings, :state

    def initialize(settings:, state:, poll_cycle:, inbox:, mirror_writer:)
      @settings = settings
      @state = state
      @poll_cycle = poll_cycle
      @inbox = inbox
      @mirror_writer = mirror_writer
      @shutdown = false
    end

    def start
      trap_signals

      until @shutdown
        tick
        sleep(@settings.polling_interval_ms / 1000.0)
      end

      @mirror_writer.mark_stopped!
    rescue StandardError => e
      @mirror_writer.mark_crashed!(e)
      raise
    end

    def shutdown!
      @shutdown = true
    end

    def tick(now: Time.current, force: false)
      @mirror_writer.heartbeat!(now: now)
      @inbox.expire_pending!(now: now, older_than_ms: @settings.command_expiration_ms)
      commands = @inbox.claim_pending!(limit: @settings.command_poll_limit, now: now)

      refresh_requested = process_commands(commands, now)
      if force || refresh_requested || poll_due?(now)
        @mirror_writer.write_snapshot(@poll_cycle.run(now: now))
      else
        @mirror_writer.write_snapshot(@poll_cycle.snapshot(nil, now))
      end

      commands.select { |command| command.command_type == "refresh" }.each { |command| @inbox.complete!(command, now: now) }
      commands
    end

    private

    def self.build_tracker(settings)
      raise ConfigResolver::Error, "tracker.kind must be linear" unless settings.tracker_kind == "linear"

      Trackers::LinearTracker.new(
        client: LinearClient.new,
        active_states: settings.active_states,
        required_labels: settings.required_labels,
        project_slug: settings.project_slug,
        assignee_id: settings.assignee_id
      )
    end

    def self.build_workspace_manager(settings)
      WorkspaceManager.new(root: settings.workspace_root, hooks: settings.hooks, hook_timeout_ms: settings.hook_timeout_ms)
    end

    def self.build_agent_runner(settings, prompt_template, workspace_manager)
      raise ConfigResolver::Error, "agent.kind must be codex" unless settings.agent_kind == "codex"

      linear_client = LinearClient.new
      dynamic_tools = DynamicTools::Router.new(tools: [ DynamicTools::LinearGraphql.new(client: linear_client) ])
      client = Agents::CodexAppServerClient.new(
        command: settings.codex_command,
        read_timeout: settings.codex_read_timeout_ms / 1000.0,
        turn_timeout: settings.codex_turn_timeout_ms / 1000.0
      )
      Agents::CodexAgent.new(prompt_template: prompt_template, client: client, workspace_manager: workspace_manager, dynamic_tools: dynamic_tools)
    end

    def process_commands(commands, now)
      commands.each do |command|
        next if command.command_type == "refresh"

        @inbox.fail!(command, "unknown command type: #{command.command_type}", now: now)
      end

      commands.any? { |command| command.command_type == "refresh" }
    end

    def poll_due?(now)
      @state.last_polled_at.blank? || @state.last_polled_at <= now - @settings.polling_interval_ms / 1000.0
    end

    def trap_signals
      Signal.trap("INT") { shutdown! }
      Signal.trap("TERM") { shutdown! }
    end
  end
end
