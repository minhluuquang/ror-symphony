class OrchestratorCommand < ApplicationRecord
  STATUSES = %w[pending processing completed failed expired].freeze
  COMMAND_TYPES = %w[refresh].freeze

  belongs_to :orchestrator_run, optional: true

  validates :command_type, presence: true
  validates :status, inclusion: { in: STATUSES }
  validates :requested_at, presence: true

  before_validation :apply_defaults

  private

  def apply_defaults
    self.status ||= "pending"
    self.requested_at ||= Time.current
    self.payload ||= {}
  end
end
