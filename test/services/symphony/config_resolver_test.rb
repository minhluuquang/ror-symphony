require "test_helper"

class Symphony::ConfigResolverTest < ActiveSupport::TestCase
  test "rejects missing Linear project slug instead of falling back" do
    error = assert_raises(Symphony::ConfigResolver::Error) do
      Symphony::ConfigResolver.new({}).resolve
    end

    assert_match "tracker.project_slug", error.message
  end

  test "resolves real Linear and Codex defaults and expands paths" do
    settings = Symphony::ConfigResolver.new(base_config).resolve

    assert_equal "linear", settings.tracker_kind
    assert_equal "ops", settings.project_slug
    assert_equal 5_000, settings.polling_interval_ms
    assert_equal 15_000, settings.stale_after_ms
    assert_equal 60_000, settings.command_expiration_ms
    assert_equal Rails.root.join("tmp/ror-symphony-workspaces"), settings.workspace_root
    assert_equal true, settings.workspace_reuse
    assert_equal true, settings.workspace_cleanup_on_terminal
    assert_equal "codex", settings.agent_kind
    assert_equal "codex app-server", settings.codex_command
    assert_equal 10_000, settings.codex_read_timeout_ms
    assert_equal 600_000, settings.codex_turn_timeout_ms
    assert_equal 30_000, settings.hook_timeout_ms
    assert_equal [], settings.hooks.fetch("after_create")
    assert_equal "127.0.0.1", settings.server_host
    assert_equal 3_000, settings.server_port
  end

  test "overrides configured values" do
    settings = Symphony::ConfigResolver.new(
      "tracker" => { "project_slug" => "ops" },
      "polling" => { "interval_ms" => 100 },
      "workspace" => { "reuse" => false },
      "agent" => { "max_concurrent_agents" => 1 },
      "server" => { "public_url" => "https://symphony.example" }
    ).resolve

    assert_equal 100, settings.polling_interval_ms
    assert_equal false, settings.workspace_reuse
    assert_equal "codex", settings.agent_kind
    assert_equal 1, settings.max_concurrent_agents
    assert_equal "https://symphony.example", settings.server_public_url
  end

  test "resolves v1 codex linear workspace and server settings" do
    ENV["LINEAR_PROJECT_SLUG_FOR_TEST"] = "ops"
    settings = Symphony::ConfigResolver.new(
      "tracker" => { "kind" => "linear", "project_slug" => "$LINEAR_PROJECT_SLUG_FOR_TEST", "assignee_id" => "user-1" },
      "agent" => { "kind" => "codex" },
      "codex" => { "command" => "codex app-server", "read_timeout_ms" => 50, "turn_timeout_ms" => 100 },
      "workspace" => { "hooks" => { "before_run" => "true" }, "hook_timeout_ms" => 200 },
      "server" => { "host" => "0.0.0.0", "port" => 3030 }
    ).resolve

    assert_equal "linear", settings.tracker_kind
    assert_equal "ops", settings.project_slug
    assert_equal "codex", settings.agent_kind
    assert_equal "codex app-server", settings.codex_command
    assert_equal 50, settings.codex_read_timeout_ms
    assert_equal 100, settings.codex_turn_timeout_ms
    assert_equal [ "true" ], settings.hooks["before_run"]
    assert_equal 200, settings.hook_timeout_ms
    assert_equal "0.0.0.0", settings.server_host
    assert_equal 3030, settings.server_port
  ensure
    ENV.delete("LINEAR_PROJECT_SLUG_FOR_TEST")
  end

  test "resolves environment values recursively" do
    with_env(
      "SYMPHONY_WORKSPACE_ROOT" => "tmp/from-env",
      "SYMPHONY_SERVER_HOST" => "127.0.0.2"
    ) do
      settings = Symphony::ConfigResolver.new(
        "tracker" => { "project_slug" => "ops" },
        "workspace" => { "root" => "${SYMPHONY_WORKSPACE_ROOT}" },
        "hooks" => { "after_create" => [ "echo ${SYMPHONY_SERVER_HOST}" ] },
        "server" => { "host" => { "env" => "SYMPHONY_SERVER_HOST" } }
      ).resolve

      assert_equal Rails.root.join("tmp/from-env"), settings.workspace_root
      assert_equal [ "echo 127.0.0.2" ], settings.hooks.fetch("after_create")
      assert_equal "127.0.0.2", settings.server_host
    end
  end

  test "rejects missing environment values" do
    error = assert_raises(Symphony::ConfigResolver::Error) do
      Symphony::ConfigResolver.new("server" => { "host" => "${SYMPHONY_MISSING_HOST}" }).resolve
    end

    assert_match "SYMPHONY_MISSING_HOST", error.message
  end

  test "rejects invalid numeric values" do
    assert_raises(Symphony::ConfigResolver::Error) do
      Symphony::ConfigResolver.new(base_config.merge("polling" => { "interval_ms" => 0 })).resolve
    end
  end

  test "rejects unknown tracker and agent kinds" do
    assert_raises(Symphony::ConfigResolver::Error) do
      Symphony::ConfigResolver.new("tracker" => { "kind" => "jira" }).resolve
    end

    assert_raises(Symphony::ConfigResolver::Error) do
      Symphony::ConfigResolver.new("agent" => { "kind" => "human" }).resolve
    end
  end

  test "rejects legacy memory and fake runtime kinds" do
    assert_raises(Symphony::ConfigResolver::Error) do
      Symphony::ConfigResolver.new("tracker" => { "kind" => "memory" }).resolve
    end

    assert_raises(Symphony::ConfigResolver::Error) do
      Symphony::ConfigResolver.new(
        "tracker" => { "project_slug" => "ops" },
        "agent" => { "kind" => "fake" }
      ).resolve
    end
  end

  test "rejects invalid workspace hooks and booleans" do
    assert_raises(Symphony::ConfigResolver::Error) do
      Symphony::ConfigResolver.new(base_config.merge("hooks" => { "after_run" => [ "" ] })).resolve
    end

    assert_raises(Symphony::ConfigResolver::Error) do
      Symphony::ConfigResolver.new(base_config.merge("workspace" => { "reuse" => "sometimes" })).resolve
    end
  end

  private

  def base_config
    {
      "tracker" => { "project_slug" => "ops" }
    }
  end

  def with_env(values)
    previous = values.keys.index_with { |key| ENV[key] }
    values.each { |key, value| ENV[key] = value }
    yield
  ensure
    previous.each do |key, value|
      value.nil? ? ENV.delete(key) : ENV[key] = value
    end
  end
end
