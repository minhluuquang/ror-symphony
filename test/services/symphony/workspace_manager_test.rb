require "test_helper"
require "fileutils"
require "tmpdir"

class Symphony::WorkspaceManagerTest < ActiveSupport::TestCase
  test "creates and reuses issue workspace" do
    Dir.mktmpdir do |dir|
      hooks = RecordingHookRunner.new
      manager = Symphony::WorkspaceManager.new(root: dir, hook_runner: hooks)

      created = manager.prepare(issue)
      reused = manager.prepare(issue)

      assert_equal Pathname(dir).join("sym-1").expand_path, created.path
      assert created.created
      assert reused.reused
      assert_equal [ "after_create" ], hooks.calls.map(&:first)
    end
  end

  test "runs lifecycle hooks and cleans up workspace" do
    Dir.mktmpdir do |dir|
      hooks = RecordingHookRunner.new
      manager = Symphony::WorkspaceManager.new(root: dir, hook_runner: hooks)
      workspace = manager.prepare(issue)

      manager.before_run(workspace, issue: issue)
      manager.after_run(workspace, issue: issue)
      manager.cleanup(workspace, issue: issue)

      refute workspace.path.exist?
      assert_equal [ "after_create", "before_run", "after_run", "before_remove" ], hooks.calls.map(&:first)
    end
  end

  test "rejects existing symlink workspace escape" do
    Dir.mktmpdir do |dir|
      root = Pathname(dir).join("workspaces")
      outside = Pathname(dir).join("outside")
      FileUtils.mkdir_p(root)
      FileUtils.mkdir_p(outside)
      File.symlink(outside, root.join("sym-1"))
      manager = Symphony::WorkspaceManager.new(root: root, hook_runner: RecordingHookRunner.new)

      error = assert_raises(Symphony::WorkspaceManager::Error) do
        manager.prepare(issue)
      end

      assert_match "escapes workspace root", error.message
    end
  end

  test "rejects reuse when disabled" do
    Dir.mktmpdir do |dir|
      manager = Symphony::WorkspaceManager.new(root: dir, reuse: false, hook_runner: RecordingHookRunner.new)

      manager.prepare(issue)

      assert_raises(Symphony::WorkspaceManager::Error) do
        manager.prepare(issue)
      end
    end
  end

  private

  class RecordingHookRunner
    attr_reader :calls

    def initialize
      @calls = []
    end

    def run(name, workspace_path:, issue:, extra_env: {})
      @calls << [ name.to_s, workspace_path.to_s, issue.identifier, extra_env ]
      []
    end
  end

  def issue
    symphony_issue(
      id: "issue-1",
      identifier: "SYM-1",
      title: "Test"
    )
  end
end
