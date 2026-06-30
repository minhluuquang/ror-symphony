require "shellwords"

module Symphony
  class ConfigResolver
    Error = Class.new(StandardError)

    Settings = Struct.new(
      :tracker_kind,
      :active_states,
      :terminal_states,
      :required_labels,
      :project_slug,
      :team_key,
      :assignee_id,
      :polling_interval_ms,
      :stale_after_ms,
      :command_poll_limit,
      :command_expiration_ms,
      :workspace_root,
      :workspace_reuse,
      :workspace_cleanup_on_terminal,
      :hooks,
      :hook_timeout_ms,
      :agent_kind,
      :max_concurrent_agents,
      :max_turns,
      :max_attempts,
      :max_retry_backoff_ms,
      :max_retry_queue_size,
      :state_concurrency_limits,
      :codex_command,
      :codex_read_timeout_ms,
      :codex_turn_timeout_ms,
      :server_host,
      :server_port,
      :server_public_url,
      :mirror_write_policy,
      keyword_init: true
    ) do
      def to_h
        {
          tracker: {
            kind: tracker_kind,
            active_states: active_states,
            terminal_states: terminal_states,
            required_labels: required_labels,
            project_slug: project_slug,
            team_key: team_key,
            assignee_id: assignee_id
          }.compact,
          polling: {
            interval_ms: polling_interval_ms
          },
          orchestrator: {
            stale_after_ms: stale_after_ms,
            command_poll_limit: command_poll_limit,
            command_expiration_ms: command_expiration_ms
          },
          workspace: {
            root: workspace_root.to_s,
            reuse: workspace_reuse,
            cleanup_on_terminal: workspace_cleanup_on_terminal,
            hooks: hooks,
            hook_timeout_ms: hook_timeout_ms
          },
          agent: {
            kind: agent_kind,
            max_concurrent_agents: max_concurrent_agents,
            max_turns: max_turns,
            max_attempts: max_attempts,
            max_retry_backoff_ms: max_retry_backoff_ms,
            codex_command: codex_command,
            codex_read_timeout_ms: codex_read_timeout_ms,
            codex_turn_timeout_ms: codex_turn_timeout_ms
          },
          codex: {
            command: codex_command,
            read_timeout_ms: codex_read_timeout_ms,
            turn_timeout_ms: codex_turn_timeout_ms
          },
          hooks: hooks.merge(timeout_ms: hook_timeout_ms),
          server: {
            host: server_host,
            port: server_port,
            public_url: server_public_url
          },
          retry: {
            max_queue_size: max_retry_queue_size
          },
          limits: {
            state_concurrency: state_concurrency_limits
          },
          mirror: {
            write_policy: mirror_write_policy
          }
        }
      end
    end

    DEFAULTS = {
      "tracker" => {
        "kind" => "linear",
        "active_states" => [ "Todo", "In Progress", "Rework" ],
        "terminal_states" => [ "Done", "Closed", "Cancelled", "Canceled", "Duplicate" ],
        "required_labels" => [],
        "project_slug" => nil,
        "team_key" => nil,
        "assignee_id" => nil
      },
      "polling" => {
        "interval_ms" => 5_000
      },
      "orchestrator" => {
        "stale_after_ms" => 15_000,
        "command_poll_limit" => 10
      },
      "workspace" => {
        "root" => "tmp/ror-symphony-workspaces",
        "reuse" => true,
        "cleanup_on_terminal" => true,
        "hooks" => {},
        "hook_timeout_ms" => 30_000
      },
      "agent" => {
        "kind" => "codex",
        "max_concurrent_agents" => 3,
        "max_turns" => 5,
        "max_attempts" => nil,
        "max_retry_backoff_ms" => 300_000,
        "codex_command" => "codex app-server",
        "codex_read_timeout_ms" => 10_000,
        "codex_turn_timeout_ms" => 600_000
      },
      "codex" => {
        "command" => nil,
        "read_timeout_ms" => nil,
        "turn_timeout_ms" => nil
      },
      "hooks" => {
        "timeout_ms" => nil,
        "after_create" => [],
        "before_run" => [],
        "after_run" => [],
        "before_remove" => []
      },
      "server" => {
        "host" => "127.0.0.1",
        "port" => 3_000,
        "public_url" => nil
      },
      "retry" => {
        "max_queue_size" => 50
      },
      "limits" => {
        "state_concurrency" => {}
      },
      "mirror" => {
        "write_policy" => "poll_cycle_and_major_events"
      }
    }.freeze

    TRACKER_KINDS = [ "linear" ].freeze
    AGENT_KINDS = [ "codex" ].freeze
    HOOK_NAMES = [ "after_create", "before_run", "after_run", "before_remove" ].freeze

    def self.load
      workflow = WorkflowLoader.new.load
      new(workflow.raw_config).resolve
    end

    def initialize(raw_config)
      @raw_config = resolve_env(raw_config || {})
    end

    def resolve
      tracker = section("tracker")
      polling = section("polling")
      orchestrator = section("orchestrator")
      workspace = section("workspace")
      agent = section("agent")
      codex = section("codex")
      hooks = hooks_section(workspace)
      server = section("server")
      retry_settings = section("retry")
      limits = section("limits")
      mirror = section("mirror")

      stale_after_ms = positive_integer(orchestrator["stale_after_ms"], "orchestrator.stale_after_ms")
      max_turns = positive_integer(agent["max_turns"], "agent.max_turns")
      tracker_kind = enum_string(tracker["kind"], "tracker.kind", TRACKER_KINDS)
      agent_kind = enum_string(agent["kind"], "agent.kind", AGENT_KINDS)
      project_slug = optional_string(tracker["project_slug"], "tracker.project_slug")
      raise Error, "tracker.project_slug is required for linear tracker" if tracker_kind == "linear" && project_slug.blank?

      Settings.new(
        tracker_kind: tracker_kind,
        active_states: string_array(tracker["active_states"], "tracker.active_states"),
        terminal_states: string_array(tracker["terminal_states"], "tracker.terminal_states"),
        required_labels: string_array(tracker["required_labels"], "tracker.required_labels"),
        project_slug: project_slug,
        team_key: optional_string(tracker["team_key"], "tracker.team_key"),
        assignee_id: optional_string(tracker["assignee_id"], "tracker.assignee_id"),
        polling_interval_ms: positive_integer(polling["interval_ms"], "polling.interval_ms"),
        stale_after_ms: stale_after_ms,
        command_poll_limit: positive_integer(orchestrator["command_poll_limit"], "orchestrator.command_poll_limit"),
        command_expiration_ms: positive_integer(orchestrator["command_expiration_ms"] || stale_after_ms * 4, "orchestrator.command_expiration_ms"),
        workspace_root: expand_path(required_string(workspace["root"], "workspace.root")),
        workspace_reuse: boolean(workspace["reuse"], "workspace.reuse"),
        workspace_cleanup_on_terminal: boolean(workspace["cleanup_on_terminal"], "workspace.cleanup_on_terminal"),
        hooks: normalize_hooks(hooks),
        hook_timeout_ms: positive_integer(hooks["timeout_ms"] || workspace["hook_timeout_ms"], "hooks.timeout_ms"),
        agent_kind: agent_kind,
        max_concurrent_agents: positive_integer(agent["max_concurrent_agents"], "agent.max_concurrent_agents"),
        max_turns: max_turns,
        max_attempts: positive_integer(agent["max_attempts"] || max_turns, "agent.max_attempts"),
        max_retry_backoff_ms: positive_integer(agent["max_retry_backoff_ms"], "agent.max_retry_backoff_ms"),
        max_retry_queue_size: positive_integer(retry_settings["max_queue_size"], "retry.max_queue_size"),
        state_concurrency_limits: positive_integer_map(limits["state_concurrency"], "limits.state_concurrency"),
        codex_command: command_string(codex["command"] || agent["codex_command"], "codex.command"),
        codex_read_timeout_ms: positive_integer(codex["read_timeout_ms"] || agent["codex_read_timeout_ms"], "codex.read_timeout_ms"),
        codex_turn_timeout_ms: positive_integer(codex["turn_timeout_ms"] || agent["codex_turn_timeout_ms"], "codex.turn_timeout_ms"),
        server_host: required_string(server["host"], "server.host"),
        server_port: positive_integer(server["port"], "server.port"),
        server_public_url: optional_string(server["public_url"], "server.public_url"),
        mirror_write_policy: mirror["write_policy"].presence || "poll_cycle_and_major_events"
      )
    end

    private

    def section(name)
      value = @raw_config[name] || {}
      raise Error, "#{name} must be a map" unless value.respond_to?(:to_h)

      DEFAULTS.fetch(name).merge(value.to_h)
    end

    def hooks_section(workspace)
      DEFAULTS.fetch("hooks")
        .merge(workspace["hooks"].to_h)
        .merge((@raw_config["hooks"] || {}).to_h)
    rescue NoMethodError
      raise Error, "workspace.hooks must be a map"
    end

    def resolve_env(value)
      case value
      when Hash
        hash = value.to_h.transform_keys(&:to_s)
        if hash.key?("env")
          resolve_env_reference(hash)
        else
          hash.transform_values { |child| resolve_env(child) }
        end
      when Array
        value.map { |child| resolve_env(child) }
      when String
        resolve_env_string(value)
      else
        value
      end
    end

    def resolve_env_string(value)
      if (match = value.match(/\A\$([A-Z0-9_]+)\z/))
        return env_value(match[1], nil)
      end

      value.gsub(/\$\{([A-Z0-9_]+)(?::-(.*?))?\}/) do
        env_value(Regexp.last_match(1), Regexp.last_match(2))
      end
    end

    def resolve_env_reference(value)
      env_name = required_string(value["env"], "env")
      default = value.key?("default") ? value["default"] : nil
      resolve_env(env_value(env_name, default))
    end

    def env_value(name, default)
      return ENV.fetch(name) if ENV.key?(name)
      return default unless default.nil?

      raise Error, "environment variable #{name} is not set"
    end

    def expand_path(value)
      path = Pathname(value.to_s)
      path.absolute? ? path : Rails.root.join(path)
    end

    def positive_integer(value, name)
      integer = Integer(value)
      raise Error, "#{name} must be positive" unless integer.positive?

      integer
    rescue ArgumentError, TypeError
      raise Error, "#{name} must be a positive integer"
    end

    def boolean(value, name)
      return value if value == true || value == false
      return true if value.to_s == "true"
      return false if value.to_s == "false"

      raise Error, "#{name} must be true or false"
    end

    def enum_string(value, name, allowed)
      string = required_string(value, name)
      return string if allowed.include?(string)

      raise Error, "#{name} must be one of: #{allowed.join(', ')}"
    end

    def required_string(value, name)
      string = value.to_s
      raise Error, "#{name} cannot be blank" if string.blank?

      string
    end

    def optional_string(value, name)
      return nil if value.nil?

      required_string(value, name)
    end

    def positive_integer_map(value, name)
      value.to_h.each_with_object({}) do |(key, raw_value), limits|
        raise Error, "#{name} cannot contain blank state names" if key.to_s.blank?

        limits[key.to_s] = positive_integer(raw_value, "#{name}.#{key}")
      end
    rescue NoMethodError
      raise Error, "#{name} must be a map"
    end

    def string_array(value, name)
      raise Error, "#{name} must be an array" unless value.is_a?(Array)

      value.map(&:to_s).tap do |values|
        raise Error, "#{name} cannot contain blank values" if values.any?(&:blank?)
      end
    end

    def normalize_hooks(value)
      hook_map = value.to_h.stringify_keys

      HOOK_NAMES.index_with do |hook_name|
        commands = hook_map.fetch(hook_name, [])
        commands = [ commands ] if commands.is_a?(String)
        raise Error, "hooks.#{hook_name} must be a command string or array" unless commands.is_a?(Array)

        commands.map(&:to_s).tap do |values|
          raise Error, "hooks.#{hook_name} cannot contain blank commands" if values.any?(&:blank?)
        end
      end
    rescue NoMethodError
      raise Error, "hooks must be a map"
    end

    def command_string(value, name)
      string = if value.is_a?(Array)
        string_array(value, name).shelljoin
      else
        required_string(value, name)
      end

      Shellwords.split(string)
      string
    rescue ArgumentError => e
      raise Error, "#{name} is not a valid command: #{e.message}"
    end
  end
end
