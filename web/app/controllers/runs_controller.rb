class RunsController < ApplicationController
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

  def run_params
    params.expect(run: [:name, :source, :visibility, :segment_steps])
  end
end
