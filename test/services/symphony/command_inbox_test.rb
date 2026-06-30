require "test_helper"

class Symphony::CommandInboxTest < ActiveSupport::TestCase
  setup do
    OrchestratorCommand.delete_all
    OrchestratorRun.delete_all
    @run = OrchestratorRun.create!(status: "starting", started_at: Time.current, config_snapshot: {})
    @inbox = Symphony::CommandInbox.new(orchestrator_run: @run)
  end

  test "claims pending commands in requested order" do
    later = OrchestratorCommand.create!(command_type: "refresh", requested_at: 2.minutes.ago)
    earlier = OrchestratorCommand.create!(command_type: "refresh", requested_at: 3.minutes.ago)

    claimed = @inbox.claim_pending!(limit: 1)

    assert_equal [ earlier.id ], claimed.map(&:id)
    assert_equal "processing", earlier.reload.status
    assert_equal "pending", later.reload.status
    assert_equal @run, earlier.orchestrator_run
  end

  test "marks commands completed and failed" do
    command = OrchestratorCommand.create!(command_type: "refresh")

    @inbox.complete!(command)
    assert_equal "completed", command.reload.status

    failed = OrchestratorCommand.create!(command_type: "refresh")
    @inbox.fail!(failed, "bad command")

    assert_equal "failed", failed.reload.status
    assert_equal "bad command", failed.error
  end

  test "expires stale pending commands" do
    stale = OrchestratorCommand.create!(command_type: "refresh", requested_at: 2.minutes.ago)
    fresh = OrchestratorCommand.create!(command_type: "refresh", requested_at: Time.current)

    @inbox.expire_pending!(older_than_ms: 60_000)

    assert_equal "expired", stale.reload.status
    assert_equal "pending", fresh.reload.status
  end
end
