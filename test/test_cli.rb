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
    assert_valid_xlsx(out_path, contains: ["Task Sheet", "YOUR BOXES", "OUTPUT SHEET", "STEPS"])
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
    assert_valid_xlsx(out_path, contains: ["INPUT VALUES", "'hello'", "'world'"])
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end

  def test_compile_xlsx_with_optimize_flag
    source = write_source("puts 1 + 2")
    out_path = File.join(@tmp_dir, "test_optimize.xlsx")
    output, status = Open3.capture2e("ruby", BIN, "compile", source, "-o", out_path, "--optimize")
    assert status.success?, "CLI failed: #{output}"
    assert_valid_xlsx(out_path, contains: ["Task Sheet", "Write the number"])
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end

  def test_compile_md_outputs_markdown
    source = write_source("puts 42")
    out_path = File.join(@tmp_dir, "test_out.md")
    output, status = Open3.capture2e("ruby", BIN, "compile", source, "--md", "-o", out_path)
    assert status.success?, "CLI failed: #{output}"
    assert_includes output.strip, "test_out.md"
    assert File.exist?(out_path)
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end

  def test_compile_md_generates_valid_worksheet
    source = write_source("puts 1 + 2")
    out_path = File.join(@tmp_dir, "test_valid.md")
    Open3.capture2e("ruby", BIN, "compile", source, "--md", "-o", out_path)
    content = File.read(out_path)

    assert_includes content, "# Task Sheet"
    assert_includes content, "## Your Boxes"
    assert_includes content, "## Output Sheet"
    assert_includes content, "## Steps"
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end

  def test_compile_md_default_output_path
    source = write_source("puts 42")
    basename = File.basename(source, ".rb")
    expected = "./#{basename}.md"
    output, status = Open3.capture2e("ruby", BIN, "compile", source, "--md")
    assert status.success?, "CLI failed: #{output}"
    assert_includes output.strip, expected
    assert File.exist?(expected)
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(expected)
  end

  def test_compile_md_with_inputs
    source = write_source('x = gets; puts x')
    out_path = File.join(@tmp_dir, "test_inputs.md")
    Open3.capture2e("ruby", BIN, "compile", source, "--md", "-o", out_path, "--inputs", "hello,world")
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
    basename = File.basename(source, ".rb")
    expected = "./#{basename}.md"
    output, status = Open3.capture2e("ruby", BIN, "run", source, "--auto")
    assert status.success?, "CLI failed: #{output}"
    assert_includes output, "Worksheet generated at:"
    assert File.exist?(expected)
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(expected)
  end

  def test_run_auto_with_optimize
    source = write_source("puts 42")
    basename = File.basename(source, ".rb")
    expected = "./#{basename}.md"
    output, status = Open3.capture2e("ruby", BIN, "run", source, "--auto", "--optimize")
    assert status.success?, "CLI failed: #{output}"
    assert_includes output, "Worksheet generated at:"
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(expected)
  end

  def test_run_auto_with_custom_output
    source = write_source("puts 42")
    out_path = File.join(@tmp_dir, "test_run.md")
    output, status = Open3.capture2e("ruby", BIN, "run", source, "--auto", "-o", out_path)
    assert status.success?, "CLI failed: #{output}"
    assert File.exist?(out_path)
  ensure
    File.delete(source) if source && File.exist?(source)
    FileUtils.rm_f(out_path)
  end

  def test_run_auto_with_non_md_extension
    source = write_source("puts 42")
    out_path = File.join(@tmp_dir, "test_run.txt")
    output, status = Open3.capture2e("ruby", BIN, "run", source, "--auto", "-o", out_path)
    assert status.success?, "CLI failed: #{output}"
    assert File.exist?(out_path)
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
end
