class OrchestratorEvent < ApplicationRecord
  belongs_to :orchestrator_run, optional: true
  belongs_to :orchestrator_command, optional: true

  validates :event_type, :occurred_at, presence: true
end
