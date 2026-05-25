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
end
