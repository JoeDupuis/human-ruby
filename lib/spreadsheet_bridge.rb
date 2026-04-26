require "json"
require "open3"
require_relative "vm_generator"

class SpreadsheetBridge
  PYTHON_SCRIPT = File.join(File.expand_path("..", __FILE__), "spreadsheet_generator.py")

  def initialize(irep, inputs: [], output_path: nil, show_raw_ops: true)
    @irep = irep
    @inputs = inputs
    @output_path = output_path
    @show_raw_ops = show_raw_ops
  end

  def generate
    data = VmGenerator.new(@irep).generate_data
    payload = {
      output_path: @output_path,
      frames: data[:frames],
      object_heap_used: data[:object_heap_used],
      inputs: @inputs,
      show_raw_ops: @show_raw_ops
    }

    output, status = try_python(JSON.generate(payload))
    abort "Spreadsheet generation failed:\n#{output}" unless status.success?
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
