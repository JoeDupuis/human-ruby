require "minitest/autorun"
require "tempfile"
require "fileutils"
require "open3"

class TestCLI < Minitest::Test
  BIN = File.expand_path("../bin/human-ruby", __dir__)

  def setup
    @tmp_dir = File.join(__dir__, "..", "tmp")
    Dir.mkdir(@tmp_dir) unless Dir.exist?(@tmp_dir)
    @worksheets_dir = File.join(__dir__, "..", "worksheets")
  end

  def write_source(code)
    path = File.join(@tmp_dir, "cli_test_#{object_id}_#{rand(10000)}.rb")
    File.write(path, code)
    path
  end

  def test_compile_outputs_worksheet_path
    source = write_source("puts 42")
    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", File.join(@tmp_dir, "test_out.md"))
    assert status.success?, "CLI failed: #{output}"
    assert_includes output.strip, "test_out.md"
    assert File.exist?(File.join(@tmp_dir, "test_out.md"))
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(File.join(@tmp_dir, "test_out.md"))
  end

  def test_compile_generates_valid_worksheet
    source = write_source("puts 1 + 2")
    out_path = File.join(@tmp_dir, "test_valid.md")
    Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path)
    content = File.read(out_path)

    assert_includes content, "# Task Sheet"
    assert_includes content, "## Your Boxes"
    assert_includes content, "## Output Sheet"
    assert_includes content, "## Steps"
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end

  def test_compile_default_output_path
    source = write_source("puts 42")
    basename = File.basename(source, ".rb")
    expected = File.join("worksheets", "#{basename}_worksheet.md")
    output, status = Open3.capture2e("ruby", BIN, "compile", source)
    assert status.success?, "CLI failed: #{output}"
    assert_includes output.strip, expected
    assert File.exist?(expected)
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(expected)
  end

  def test_compile_with_inputs
    source = write_source('x = gets; puts x')
    out_path = File.join(@tmp_dir, "test_inputs.md")
    Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path, "--inputs", "hello,world")
    content = File.read(out_path)

    assert_includes content, "## Input Values"
    assert_includes content, '"hello"'
    assert_includes content, '"world"'
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end

  def test_run_auto_mode
    source = write_source("puts 42")
    output, status = Open3.capture2e("ruby", BIN, "run", source, "--auto")
    assert status.success?, "CLI failed: #{output}"
    assert_includes output, "Worksheet generated at:"
  ensure
    File.delete(source) if source && File.exist?(source)
    basename = File.basename(source, ".rb")
    FileUtils.rm_f(File.join("worksheets", "#{basename}_worksheet.md"))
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

  def test_compile_with_optimize_flag
    source = write_source("puts 1 + 2")
    out_path = File.join(@tmp_dir, "test_optimize.md")
    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path, "--optimize")
    assert status.success?, "CLI failed: #{output}"
    content = File.read(out_path)
    assert_includes content, "# Task Sheet"
    assert_includes content, "Write a number"
    assert_includes content, "**3**"
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end

  def test_run_auto_with_optimize
    source = write_source("puts 42")
    output, status = Open3.capture2e("ruby", BIN, "run", source, "--auto", "--optimize")
    assert status.success?, "CLI failed: #{output}"
    assert_includes output, "Worksheet generated at:"
  ensure
    File.delete(source) if source && File.exist?(source)
    basename = File.basename(source, ".rb")
    FileUtils.rm_f(File.join("worksheets", "#{basename}_worksheet.md"))
  end
end
