class Run < ApplicationRecord
  VISIBILITIES = %w[pool private].freeze
  MAX_SOURCE_LENGTH = 10_000
  STATUSES = %w[queued compiling running waiting_stdin succeeded failed].freeze

  has_secure_token :token
  has_many :segments, dependent: :destroy
  has_many :terminal_events, dependent: :destroy
  has_many :stdin_lines, dependent: :destroy

  validates :source, presence: true
  validates :source, length: { maximum: MAX_SOURCE_LENGTH }, on: :create
  validates :name, presence: true, length: { maximum: 60 }, on: :create
  validates :visibility, inclusion: { in: VISIBILITIES }
  validates :status, inclusion: { in: STATUSES }
  validates :segment_steps, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 1000 }

  after_update_commit -> { broadcast_refresh_later_to self }

  def to_param = token

  def pool? = visibility == "pool"
  def owned_by?(worker_id) = owner_id == worker_id
  def finished? = %w[succeeded failed].include?(status)
  def waiting_stdin? = status == "waiting_stdin"
end
