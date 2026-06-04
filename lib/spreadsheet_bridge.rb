require "json"
require "open3"
require_relative "vm_generator"

class SpreadsheetBridge
  PYTHON_SCRIPT = File.join(File.expand_path("..", __FILE__), "spreadsheet_generator.py")

  def initialize(irep, inputs: [], output_path: nil, show_raw_ops: true, hide_debug: false, max_stack_depth: 8, object_heap_size: 500, segment_frames: 0, platform: "spreadsheet", keep_values: false)
    @irep = irep
    @inputs = inputs
    @output_path = output_path
    @show_raw_ops = show_raw_ops
    @hide_debug = hide_debug
    @max_stack_depth = max_stack_depth
    @object_heap_size = object_heap_size
    @segment_frames = segment_frames
    @platform = platform
    @keep_values = keep_values
  end

  def generate
    data = VmGenerator.new(@irep, segment_frames: @segment_frames).generate_data
    heap_seed = (data[:builtin_heap_seed] || []) + argv_heap_seed(data[:scan])
    payload = {
      output_path: @output_path,
      frames: data[:frames],
      scan: serialize_scan(data[:scan]),
      object_heap_used: data[:object_heap_used],
      builtin_heap_seed: heap_seed,
      inputs: @inputs,
      show_raw_ops: @show_raw_ops,
      hide_debug: @hide_debug,
      max_stack_depth: @max_stack_depth,
      object_heap_size: @object_heap_size,
      segment_frames: @segment_frames,
      platform: @platform,
      keep_values: @keep_values
    }

    output, status = try_python(JSON.generate(payload))
    abort "Spreadsheet generation failed:\n#{output}" unless status.success?
    @output_path
  end

  private

  # When the user program reads the ARGV constant, pre-seed an Array on
  # the ObjectHeap holding the `--inputs` values. GETCONST resolves the
  # name to `obj_argv` (via the Constant|name|ARGV row), and the element
  # rows feed the standard Array `[]`/`length` lookups.
  #
  # Row order matters: the SEND class-chain lookup reads column D from
  # the FIRST row matching the receiver's obj_id (see
  # lib/opcodes/send_ritual.rb's receiver_class_name). The Array-class
  # rows must come first so that lookup returns "Array" (resolving via
  # the stitched-in obj_Array). The Constant|name|ARGV row goes last —
  # it's only used by GETCONST, which keys on class_key_value and is
  # row-order-independent.
  def argv_heap_seed(scan)
    return [] unless scan[:uses_argv]
    rows = []
    rows << ["obj_argv", "length", @inputs.length.to_s, "Array"]
    @inputs.each_with_index do |val, i|
      rows << ["obj_argv", i.to_s, val.to_s, "Array"]
    end
    rows << ["obj_argv", "name", "ARGV", "Constant"]
    rows
  end

  def serialize_scan(scan)
    {
      ivar_names: scan[:ivar_names].map(&:to_s).sort,
      class_names: scan[:class_names],
      max_nregs: scan[:max_nregs],
      total_ireps: scan[:total_ireps],
      uses_object_heap: scan[:uses_object_heap],
      uses_strings: scan[:uses_strings],
      uses_arrays: scan[:uses_arrays],
      uses_hashes: scan[:uses_hashes],
      uses_argv: scan[:uses_argv],
      uses_stdin: scan[:uses_stdin],
      uses_extension: scan[:uses_extension]
    }
  end

  def try_python(json_input)
    Open3.capture2e("python3", PYTHON_SCRIPT, stdin_data: json_input)
  end
end
