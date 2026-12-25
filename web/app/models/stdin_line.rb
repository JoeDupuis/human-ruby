class StdinLine < ApplicationRecord
  MAX_BODY_LENGTH = 1_000

  belongs_to :run

  scope :pending, -> { where(consumed_at: nil).order(:id) }
end
