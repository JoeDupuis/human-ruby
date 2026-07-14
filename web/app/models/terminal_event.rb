class TerminalEvent < ApplicationRecord
  KINDS = %w[stdout stdin system].freeze

  belongs_to :run

  validates :kind, inclusion: { in: KINDS }

  after_create_commit -> { broadcast_refresh_later_to run }
end
