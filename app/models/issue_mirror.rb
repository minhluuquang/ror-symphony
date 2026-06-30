class IssueMirror < ApplicationRecord
  RUNTIME_STATUSES = %w[unclaimed running retrying blocked completed failed released].freeze

  validates :issue_id, :identifier, :title, :state, presence: true
  validates :runtime_status, inclusion: { in: RUNTIME_STATUSES }
end
