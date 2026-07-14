class ApplicationController < ActionController::Base
  allow_browser versions: :modern

  stale_when_importmap_changes

  before_action :ensure_worker_id

  helper_method :current_worker_id

  private

  def current_worker_id
    session[:worker_id]
  end

  def ensure_worker_id
    session[:worker_id] ||= SecureRandom.hex(16)
  end
end
