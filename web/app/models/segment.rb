class Segment < ApplicationRecord
  STATUSES = %w[open claimed submitted settled cancelled].freeze

  has_secure_token :token
  belongs_to :run

  validates :position, presence: true
  validates :dispatch_id, presence: true
  validates :status, inclusion: { in: STATUSES }
  validates :outcome, inclusion: { in: %w[done stuck] }, allow_nil: true

  scope :claimable, -> { where(status: "open") }
  scope :in_pool, -> { joins(:run).where(runs: { visibility: "pool" }) }

  after_create_commit :broadcast_refresh
  after_update_commit :broadcast_refresh

  def to_param = token

  def open? = status == "open"
  def claimed? = status == "claimed"
  def submitted? = status == "submitted"
  def finished? = %w[submitted settled cancelled].include?(status)
  def claimed_by?(worker_id) = claimant_id.present? && claimant_id == worker_id

  # Claim-once: a single conditional UPDATE — only one concurrent claimer can
  # flip open → claimed, everyone else matches zero rows.
  def claim_by(worker_id)
    rows = self.class.where(id: id, status: "open").update_all(
      status: "claimed", claimant_id: worker_id,
      claimed_at: Time.current, updated_at: Time.current
    )
    reload
    broadcast_refresh if rows == 1
    rows == 1
  end

  def submit(outcome:, comment: nil)
    update!(status: "submitted", outcome: outcome, comment: comment, submitted_at: Time.current)
  end

  private

  def broadcast_refresh
    broadcast_refresh_later_to run
    broadcast_refresh_later_to "pool" if run.pool?
  end
end
