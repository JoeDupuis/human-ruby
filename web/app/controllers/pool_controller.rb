class PoolController < ApplicationController
  def index
    @segments = Segment.in_pool.claimable.order(created_at: :desc).limit(100)
  end
end
