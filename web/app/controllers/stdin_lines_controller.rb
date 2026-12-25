class StdinLinesController < ApplicationController
  def create
    run = Run.find_by!(token: params[:run_token])
    unless run.waiting_stdin?
      redirect_to run_path(run), alert: "The program isn't asking for input right now."
      return
    end

    body = params[:body].to_s.first(StdinLine::MAX_BODY_LENGTH)
    run.stdin_lines.create!(body: body)
    run.terminal_events.create!(kind: "stdin", body: body)
    redirect_to run_path(run)
  end
end
