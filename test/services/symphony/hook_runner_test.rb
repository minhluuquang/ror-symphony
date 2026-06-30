require "test_helper"
require "rbconfig"
require "tmpdir"

class Symphony::HookRunnerTest < ActiveSupport::TestCase
  test "runs hooks in the workspace with symphony environment" do
    Dir.mktmpdir do |dir|
      workspace = Pathname(dir)
      runner = Symphony::HookRunner.new(
        hooks: {
          "before_run" => [
            [
              RbConfig.ruby,
              "-e",
              "File.write('marker.txt', ENV.fetch('SYMPHONY_ISSUE_IDENTIFIER')); puts ENV.fetch('SYMPHONY_WORKSPACE_PATH')"
            ]
          ]
        },
        timeout_ms: 1000
      )

      result = runner.run("before_run", workspace_path: workspace, issue: issue).first

      assert_equal 0, result.status
      assert_equal "SYM-1", workspace.join("marker.txt").read
      assert_includes result.stdout, workspace.to_s
    end
  end

  test "raises when a hook exits unsuccessfully" do
    Dir.mktmpdir do |dir|
      runner = Symphony::HookRunner.new(
        hooks: { "after_run" => [ [ RbConfig.ruby, "-e", "warn 'failed hook'; exit 7" ] ] },
        timeout_ms: 1000
      )

      error = assert_raises(Symphony::HookRunner::Error) do
        runner.run("after_run", workspace_path: dir, issue: issue)
      end

      assert_match "status 7", error.message
      assert_match "failed hook", error.message
    end
  end

  test "raises when a hook times out" do
    Dir.mktmpdir do |dir|
      runner = Symphony::HookRunner.new(
        hooks: { "before_remove" => [ [ RbConfig.ruby, "-e", "sleep 2" ] ] },
        timeout_ms: 50
      )

      assert_raises(Symphony::HookRunner::TimeoutError) do
        runner.run("before_remove", workspace_path: dir, issue: issue)
      end
    end
  end

  private

  def issue
    symphony_issue(
      id: "issue-1",
      identifier: "SYM-1",
      title: "Test"
    )
  end
end
