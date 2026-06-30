class OrchestratorRun < ApplicationRecord
  STATUSES = %w[starting running stopped crashed].freeze

  has_many :orchestrator_commands, dependent: :nullify
  has_many :orchestrator_events, dependent: :nullify

  validates :status, inclusion: { in: STATUSES }
  validates :started_at, presence: true

  scope :latest_first, -> { order(started_at: :desc, id: :desc) }

  def stale?(threshold_ms:)
    return true if last_heartbeat_at.blank?

    last_heartbeat_at < Time.current - threshold_ms.to_i / 1000.0
  end

  def heartbeat!(at: Time.current)
    update!(status: "running", last_heartbeat_at: at)
  end

  def stop!(at: Time.current)
    update!(status: "stopped", stopped_at: at, last_heartbeat_at: at)
  end

  def crash!(message, at: Time.current)
    update!(status: "crashed", stopped_at: at, last_heartbeat_at: at, error: message)
  end
end
