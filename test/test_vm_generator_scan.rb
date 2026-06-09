require "minitest/autorun"
require "tempfile"
require "bytecode_parser"
require "vm_generator"

class TestVmGeneratorScan < Minitest::Test
  DEMO = File.expand_path("../examples/talk_demo.rb", __dir__)

  def setup
    irep = BytecodeParser.new(DEMO).parse
    @data = VmGenerator.new(irep).generate_data
    @scan = @data[:scan]
  end

  # A slice carrier holds the `:__slice` marker in its structured substeps.
  def step_mentions?(step, marker)
    subs = step[:substeps]
    return false unless subs.is_a?(Array)
    subs.any? do |sub|
      [sub["desc"], sub["value"], sub["link"], *(sub["paste"] || [])].any? do |cell|
        cell.is_a?(String) && cell.include?(marker)
      end
    end
  end

  def test_scan_present_in_generate_data
    refute_nil @scan, "generate_data must include :scan"
  end

  def test_scan_collects_ivars
    assert_includes @scan[:ivar_names], :"@count"
  end

  def test_scan_collects_class_names
    assert_includes @scan[:class_names], "Counter"
  end

  def test_scan_max_nregs_covers_largest_frame
    assert_operator @scan[:max_nregs], :>=, 4
    largest = @data[:frames].map { |f| f[:nregs] }.max
    assert_equal largest, @scan[:max_nregs]
  end

  def test_scan_total_ireps_matches_frames
    assert_equal @data[:frames].length, @scan[:total_ireps]
    assert_operator @scan[:total_ireps], :>=, 5
  end

  def test_scan_flags_object_heap_use
    assert @scan[:uses_object_heap], "talk_demo defines a class & uses ivars"
  end

  def test_scan_flags_for_unused_features
    refute @scan[:uses_arrays], "talk_demo has no array literals"
    refute @scan[:uses_hashes], "talk_demo has no hash literals"
    refute @scan[:uses_argv], "talk_demo never reads ARGV"
  end

  def test_scan_flags_argv_when_read
    Tempfile.create(["argv_scan", ".rb"]) do |f|
      f.write("puts ARGV[0]\n")
      f.flush
      irep = BytecodeParser.new(f.path).parse
      scan = VmGenerator.new(irep).generate_data[:scan]
      assert scan[:uses_argv], "GETCONST(ARGV) must set scan[:uses_argv]"
      assert scan[:uses_object_heap],
        "uses_argv must imply object_heap (the seed rows need somewhere to live)"
    end
  end

  def test_object_heap_used_alias_matches_scan
    assert_equal @scan[:uses_object_heap], @data[:object_heap_used]
  end

  def test_primitive_send_skips_synthetic_resume_step
    Tempfile.create(["primitive_send", ".rb"]) do |f|
      f.write("puts 1 + 2\n")
      f.flush
      irep = BytecodeParser.new(f.path).parse
      data = VmGenerator.new(irep).generate_data
      main = data[:frames].first
      synthetic_steps = main[:steps].select { |s| s[:synthetic] }
      send_steps = main[:steps].select { |s| %w[SEND SSEND SEND0 SSEND0 SENDB SSENDB SENDB0 SSENDB0].include?(s[:op]) }
      refute_empty send_steps, "expected at least one SEND op for `puts 1 + 2`"
      assert_empty synthetic_steps,
        "primitive SENDs (:+, :puts) must not emit a post-return RESUME step"
    end
  end

  def test_user_method_send_keeps_synthetic_resume_step
    Tempfile.create(["user_send", ".rb"]) do |f|
      f.write("def foo; 1; end\nfoo\n")
      f.flush
      irep = BytecodeParser.new(f.path).parse
      data = VmGenerator.new(irep).generate_data
      main = data[:frames].first
      synthetic_steps = main[:steps].select { |s| s[:synthetic] }
      assert_equal 1, synthetic_steps.length,
        "non-primitive SEND must emit a post-return RESUME step"
    end
  end

  def test_range_slice_does_not_crash_generation
    Tempfile.create(["range_slice", ".rb"]) do |f|
      f.write("arr = [10, 20, 30, 40]\nputs arr[1..].length\n")
      f.flush
      irep = BytecodeParser.new(f.path).parse
      data = VmGenerator.new(irep).generate_data
      main = data[:frames].first
      ops = main[:steps].map { |s| s[:op] }
      assert_includes ops, "RANGE_INC"
      slice_carrier = main[:steps].find { |s| %w[GETIDX SEND].include?(s[:op]) && step_mentions?(s, ":__slice") }
      refute_nil slice_carrier,
        "expected a GETIDX or SEND :[] step that dispatches to Array#__slice"
    end
  end

  def test_range_slice_optimized_uses_getidx
    Tempfile.create(["range_slice_opt", ".rb"]) do |f|
      f.write("arr = [10, 20, 30, 40]\nputs arr[1..].length\n")
      f.flush
      irep = BytecodeParser.new(f.path, optimize: true).parse
      data = VmGenerator.new(irep).generate_data
      main = data[:frames].first
      getidx_step = main[:steps].find { |s| s[:op] == "GETIDX" }
      refute_nil getidx_step, "optimized bytecode must contain a GETIDX for arr[1..]"
      assert step_mentions?(getidx_step, ":__slice"),
        "GETIDX following RANGE_INC must dispatch to Array#__slice"
    end
  end

  def test_range_slice_emits_synthetic_resume
    Tempfile.create(["range_slice_resume", ".rb"]) do |f|
      f.write("arr = [10, 20, 30, 40]\nputs arr[1..3].length\n")
      f.flush
      irep = BytecodeParser.new(f.path).parse
      data = VmGenerator.new(irep).generate_data
      main = data[:frames].first
      send_idx = main[:steps].index { |s| %w[GETIDX SEND].include?(s[:op]) && step_mentions?(s, ":__slice") }
      refute_nil send_idx, "expected a slice-dispatching step"
      assert_equal "RESUME", main[:steps][send_idx + 1][:op],
        "slice dispatch must be followed by a synthetic RESUME step (frame-changing)"
    end
  end

  def test_array_slice_irep_is_stitched_in
    Tempfile.create(["range_stitch", ".rb"]) do |f|
      f.write("arr = [10, 20]\nputs arr[0..0].length\n")
      f.flush
      irep = BytecodeParser.new(f.path).parse
      data = VmGenerator.new(irep).generate_data
      assert data[:frames].any? { |fr| fr[:name] == "__slice" },
        "Array#__slice irep must be stitched in as a top-level frame when slicing appears"
      assert data[:builtin_heap_seed].any? { |row| row[1] == ":__slice" },
        "Array obj must be seeded with :__slice on the builtin heap"
    end
  end

  def test_integer_times_irep_is_stitched_in
    Tempfile.create(["times_stitch", ".rb"]) do |f|
      f.write("3.times { |i| puts i }\n")
      f.flush
      irep = BytecodeParser.new(f.path).parse
      data = VmGenerator.new(irep).generate_data
      assert data[:frames].any? { |fr| fr[:name] == "times" },
        "Integer#times irep must be stitched in as a top-level frame when `n.times` appears"
      assert data[:builtin_heap_seed].any? { |row| row[0] == "obj_Integer" && row[1] == "name" && row[2] == "Integer" },
        "obj_Integer must be seeded with Class|name|Integer on the builtin heap"
      assert data[:builtin_heap_seed].any? { |row| row[0] == "obj_Integer" && row[1] == ":times" },
        "obj_Integer must be seeded with :times → times irep on the builtin heap"
    end
  end

  def test_integer_times_send_is_frame_changing
    Tempfile.create(["times_resume", ".rb"]) do |f|
      f.write("3.times { |i| puts i }\n")
      f.flush
      irep = BytecodeParser.new(f.path).parse
      data = VmGenerator.new(irep).generate_data
      main = data[:frames].first
      sendb_idx = main[:steps].index { |s| s[:op] == "SENDB" && s[:signature].to_s.include?(":times") }
      refute_nil sendb_idx, "expected a SENDB :times step"
      assert_equal "RESUME", main[:steps][sendb_idx + 1][:op],
        "SENDB :times must be followed by a synthetic RESUME step (frame-changing dispatch)"
    end
  end

  def test_scan_flags_stdin_when_gets_called
    Tempfile.create(["gets_scan", ".rb"]) do |f|
      f.write("x = gets\nputs x\n")
      f.flush
      irep = BytecodeParser.new(f.path).parse
      scan = VmGenerator.new(irep).generate_data[:scan]
      assert scan[:uses_stdin],
        "SEND :gets must set scan[:uses_stdin] (drives the stdin section in the workbook)"
    end
  end

  def test_scan_does_not_flag_stdin_for_unrelated_programs
    refute @scan[:uses_stdin], "talk_demo never calls `gets`"
  end

  def test_gets_is_primitive_no_synthetic_resume
    # `gets` (SSEND0 :gets) must hit the primitive table, NOT the SEND
    # ritual that opens a new frame — otherwise the user steps through
    # a non-existent irep for the Kernel method.
    Tempfile.create(["gets_primitive", ".rb"]) do |f|
      f.write("x = gets\nputs x\n")
      f.flush
      irep = BytecodeParser.new(f.path).parse
      data = VmGenerator.new(irep).generate_data
      main = data[:frames].first
      gets_step = main[:steps].find { |s| s[:signature].to_s.include?(":gets") }
      refute_nil gets_step, "expected an SSEND0 :gets step"
      refute gets_step[:synthetic], "the gets step itself isn't synthetic"
      gets_idx = main[:steps].index(gets_step)
      assert_operator gets_idx + 1, :<, main[:steps].length,
        "gets must not be the final step"
      next_step = main[:steps][gets_idx + 1]
      refute_equal "RESUME", next_step[:op],
        "gets primitive must NOT emit a post-return RESUME step"
    end
  end

  def test_range_inc_flags_object_heap_use
    Tempfile.create(["range_only", ".rb"]) do |f|
      f.write("r = (1..3)\nputs r\n")
      f.flush
      irep = BytecodeParser.new(f.path).parse
      data = VmGenerator.new(irep).generate_data
      assert data[:scan][:uses_object_heap],
        "RANGE_INC must flag uses_object_heap so the heap sheet renders"
    end
  end
end
