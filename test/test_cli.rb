require "minitest/autorun"
require "tempfile"
require "fileutils"
require "open3"

class TestCLI < Minitest::Test
  BIN = File.expand_path("../bin/human-ruby", __dir__)

  def setup
    @tmp_dir = File.join(__dir__, "..", "tmp")
    Dir.mkdir(@tmp_dir) unless Dir.exist?(@tmp_dir)
  end

  def write_source(code)
    path = File.join(@tmp_dir, "cli_test_#{object_id}_#{rand(10000)}.rb")
    File.write(path, code)
    path
  end

  def assert_valid_xlsx(path, contains: [])
    assert File.exist?(path), "xlsx file not created at #{path}"
    assert File.size(path) > 0, "xlsx file is empty"
    assert_equal "PK\x03\x04".b, File.binread(path, 4), "#{path} is not a zip file"
    return if contains.empty?

    output, status = Open3.capture2("unzip", "-p", path)
    assert status.success?, "failed to unzip xlsx"
    contains.each do |snippet|
      assert_includes output, snippet
    end
  end

  def test_compile_outputs_xlsx_path
    source = write_source("puts 42")
    out_path = File.join(@tmp_dir, "test_out.xlsx")
    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path)
    assert status.success?, "CLI failed: #{output}"
    assert_includes output.strip, "test_out.xlsx"
    assert_valid_xlsx(out_path)
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end

  def test_compile_generates_valid_xlsx
    source = write_source("puts 1 + 2")
    out_path = File.join(@tmp_dir, "test_valid.xlsx")
    Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path)
    assert_valid_xlsx(out_path, contains: ["irep_main", "REGISTERS", "STEPS", "stdout"])
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end

  def test_compile_default_output_is_xlsx_in_cwd
    source = write_source("puts 42")
    basename = File.basename(source, ".rb")
    expected = "./#{basename}.xlsx"
    output, status = Open3.capture2e("ruby", BIN, "compile", source)
    assert status.success?, "CLI failed: #{output}"
    assert_includes output.strip, expected
    assert_valid_xlsx(expected)
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(expected)
  end

  def test_compile_xlsx_with_inputs
    source = write_source('x = gets; puts x')
    out_path = File.join(@tmp_dir, "test_inputs.xlsx")
    Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path, "--inputs", "hello,world")
    assert_valid_xlsx(out_path, contains: ["stdin", "'hello'", "'world'"])
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end

  def test_compile_xlsx_with_optimize_flag
    source = write_source("puts 1 + 2")
    out_path = File.join(@tmp_dir, "test_optimize.xlsx")
    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path, "--optimize")
    assert status.success?, "CLI failed: #{output}"
    assert_valid_xlsx(out_path, contains: ["irep_main", "STEPS"])
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end

  def test_no_command_shows_usage
    output, status = Open3.capture2e("ruby", BIN)
    refute status.success?
    assert_includes output, "Usage:"
  end

  def test_compile_no_source_shows_usage
    output, status = Open3.capture2e("ruby", BIN, "compile")
    refute status.success?
    assert_includes output, "Usage:"
  end

  def test_compile_xlsx_shows_raw_op_column_by_default
    source = write_source("puts 1 + 2")
    out_path = File.join(@tmp_dir, "test_raw_on.xlsx")
    Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path)
    assert_valid_xlsx(out_path, contains: ["<t>Op</t>", "<t>LOADI_1 R2</t>", "<t>SEND R2 :+ n=1</t>"])
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end

  def test_compile_max_stack_depth_sizes_vmstack
    source = write_source("puts 1")
    out_path = File.join(@tmp_dir, "test_depth.xlsx")
    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path, "--max-stack-depth", "4")
    assert status.success?, "CLI failed: #{output}"
    assert_valid_xlsx(out_path, contains: ["max_stack_depth=4"])
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end

  def test_compile_overwrites_existing_when_stdin_not_a_tty
    source = write_source("puts 1")
    out_path = File.join(@tmp_dir, "test_existing.xlsx")
    File.write(out_path, "stale-content")
    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path)
    assert status.success?, "CLI failed: #{output}"
    assert_valid_xlsx(out_path)
    refute_includes File.binread(out_path), "stale-content"
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end

  def test_compile_xlsx_hides_raw_op_column_with_flag
    source = write_source("puts 1 + 2")
    out_path = File.join(@tmp_dir, "test_raw_off.xlsx")
    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path, "--no-raw-ops")
    assert status.success?, "CLI failed: #{output}"
    raw = Open3.capture2("unzip", "-p", out_path).first
    refute_includes raw, "<t>Op</t>"
    refute_includes raw, "LOADI_1 R2"
    assert_includes raw, "Set R2 to:"
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end
end
