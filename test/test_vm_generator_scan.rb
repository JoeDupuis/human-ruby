require "minitest/autorun"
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
  end

  def test_object_heap_used_alias_matches_scan
    assert_equal @scan[:uses_object_heap], @data[:object_heap_used]
  end
end
