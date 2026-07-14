class StdinLine < ApplicationRecord
  belongs_to :run

  scope :pending, -> { where(consumed_at: nil).order(:id) }
end
