require "json"
require "open3"
require_relative "vm_generator"

class SpreadsheetBridge
  PYTHON_SCRIPT = File.join(File.expand_path("..", __FILE__), "spreadsheet_generator.py")

  def initialize(irep, inputs: [], output_path: nil, show_raw_ops: true, hide_debug: false, max_stack_depth: 8, keep_values: false)
    @irep = irep
    @inputs = inputs
    @output_path = output_path
    @show_raw_ops = show_raw_ops
    @hide_debug = hide_debug
    @max_stack_depth = max_stack_depth
    @keep_values = keep_values
  end

  def generate
    data = VmGenerator.new(@irep).generate_data
    payload = {
      output_path: @output_path,
      frames: data[:frames],
      scan: serialize_scan(data[:scan]),
      object_heap_used: data[:object_heap_used],
      builtin_heap_seed: data[:builtin_heap_seed] || [],
      inputs: @inputs,
      show_raw_ops: @show_raw_ops,
      hide_debug: @hide_debug,
      max_stack_depth: @max_stack_depth,
      keep_values: @keep_values
    }

    output, status = try_python(JSON.generate(payload))
    abort "Spreadsheet generation failed:\n#{output}" unless status.success?
    @output_path
  end

  private

  def serialize_scan(scan)
    {
      ivar_names: scan[:ivar_names].map(&:to_s).sort,
      class_names: scan[:class_names],
      max_nregs: scan[:max_nregs],
      total_ireps: scan[:total_ireps],
      uses_object_heap: scan[:uses_object_heap],
      uses_strings: scan[:uses_strings],
      uses_arrays: scan[:uses_arrays],
      uses_hashes: scan[:uses_hashes]
    }
  end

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
