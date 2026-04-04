require "json"
require "open3"

class SpreadsheetBridge
  PYTHON_SCRIPT = File.join(File.expand_path("..", __FILE__), "spreadsheet_generator.py")

  def initialize(irep, inputs: [], output_path: nil)
    @irep = irep
    @inputs = inputs
    @output_path = output_path
  end

  def generate
    generator = SpreadsheetInstructionGenerator.new(@irep, inputs: @inputs)
    data = generator.generate_data
    data[:output_path] = @output_path

    json_input = JSON.generate(data)

    output, status = try_python(json_input)
    unless status.success?
      abort "Spreadsheet generation failed:\n#{output}"
    end
    @output_path
  end

  private

  def try_python(json_input)
    output, status = Open3.capture2e("python3", PYTHON_SCRIPT, stdin_data: json_input)
    return [output, status] if status.success?

    Open3.capture2e(
      "nix-shell", "-p", "python3Packages.openpyxl",
      "--run", "python3 #{PYTHON_SCRIPT}",
      stdin_data: json_input
    )
  end
end
