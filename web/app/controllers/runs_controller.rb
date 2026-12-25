class RunsController < ApplicationController
  # Each run holds a worker thread and an upload to OneDrive. The per-address
  # limit is loose because a conference audience shares one address.
  rate_limit to: 10, within: 10.minutes, only: :create, name: "session",
             by: -> { current_worker_id }, with: :too_many_runs
  rate_limit to: 200, within: 10.minutes, only: :create, name: "address", with: :too_many_runs

  def new
    @run = Run.new(segment_steps: 0)
  end

  def create
    @run = Run.new(run_params.merge(owner_id: current_worker_id))
    if @run.save
      RunJob.perform_later(@run)
      redirect_to run_path(@run)
    else
      render :new, status: :unprocessable_entity
    end
  end

  def show
    @run = Run.find_by!(token: params[:token])
  end

  private

  def too_many_runs
    redirect_to root_path, alert: "Too many programs submitted in a short time. Try again in a few minutes."
  end

  def run_params
    params.expect(run: [:name, :source, :visibility, :segment_steps])
  end
end
