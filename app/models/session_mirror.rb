class SessionMirror < ApplicationRecord
  STATUSES = %w[running retrying blocked completed failed].freeze

  validates :session_id, :issue_id, :issue_identifier, presence: true
  validates :status, inclusion: { in: STATUSES }
end
