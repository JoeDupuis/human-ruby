class SegmentsController < ApplicationController
  before_action :set_segment

  def show
  end

  def claim
    if @segment.claim_by(current_worker_id)
      redirect_to segment_path(@segment)
    else
      redirect_to segment_path(@segment), alert: "This program was already claimed by someone else."
    end
  end

  # Always answer with a redirect: the page re-renders the segment's real
  # state. A bare error (e.g. clicking Done after auto-detect already
  # submitted) would leave the user on a stale page with dead buttons.
  def complete
    if @segment.claimed? && @segment.claimed_by?(current_worker_id)
      outcome = params[:outcome] == "stuck" ? "stuck" : "done"
      @segment.submit(outcome: outcome, comment: params[:comment].to_s.first(1_000).presence)
      redirect_back fallback_location: segment_path(@segment), notice: "Thanks! Your work was submitted."
    elsif @segment.claimed?
      redirect_back fallback_location: segment_path(@segment), alert: "This task belongs to another worker."
    else
      redirect_back fallback_location: segment_path(@segment), notice: "This task was already wrapped up — you're all set."
    end
  end

  private

  def set_segment
    @segment = Segment.find_by!(token: params[:token])
  end
end
