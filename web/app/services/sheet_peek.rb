class SheetPeek
  READER_SCRIPT = File.expand_path("../../../lib/spreadsheet_reader.py", __dir__)

  def self.state(path)
    output, status = HumanRuby::PythonScript.run(READER_SCRIPT, { path: path })
    return {} unless status.success?

    JSON.parse(output)
  rescue JSON::ParserError
    {}
  end

  def self.stdout_lines(path)
    parsed = state(path)
    parsed["ok"] ? Array(parsed["stdout"]) : []
  end

  # Has the walkthrough reached a stop the runner can act on? True when the
  # program finished (CallStack empty), wrote any Exit_code (real exit or a
  # stdin/extension park), or crossed the fixed-size segment fence.
  def self.stopped?(path, segment_steps: 0)
    parsed = state(path)
    return false unless parsed["ok"]
    return true if parsed["done"] || parsed["exit_code"].to_s.strip != ""

    segment_steps.positive? &&
      (parsed["step_total"].to_i - parsed["step_base"].to_i) >= segment_steps
  end
end
