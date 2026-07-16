module ApplicationHelper
  def premade_program_option_label(program)
    steps = program.steps ? "~#{program.steps} steps" : "steps depend on your input"
    "#{program.name} — #{program.blurb} (#{steps})"
  end
end
