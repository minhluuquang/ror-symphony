module Symphony
  class CommandInbox
    def initialize(orchestrator_run:)
      @orchestrator_run = orchestrator_run
    end

    def expire_pending!(now: Time.current, older_than_ms:)
      cutoff = now - older_than_ms.to_i / 1000.0
      OrchestratorCommand
        .where(status: "pending")
        .where("requested_at < ?", cutoff)
        .update_all(status: "expired", expired_at: now, completed_at: now, error: "command expired", updated_at: now)
    end

    def claim_pending!(limit:, now: Time.current)
      OrchestratorCommand.transaction do
        relation = OrchestratorCommand.where(status: "pending").order(:requested_at, :id).limit(limit)
        relation = relation.lock(postgresql? ? "FOR UPDATE SKIP LOCKED" : true)

        relation.to_a.each do |command|
          command.update!(status: "processing", started_at: now, orchestrator_run: @orchestrator_run)
        end
      end
    end

    def complete!(command, now: Time.current)
      command.update!(status: "completed", completed_at: now, error: nil)
    end

    def fail!(command, message, now: Time.current)
      command.update!(status: "failed", completed_at: now, error: message)
    end

    private

    def postgresql?
      ActiveRecord::Base.connection.adapter_name.match?(/postgresql/i)
    end
  end
end
