require "minitest/autorun"
require "fileutils"
require "open3"

class TestE2E < Minitest::Test
  BIN = File.expand_path("../bin/human-ruby", __dir__)
  DEMO = File.expand_path("../examples/talk_demo.rb", __dir__)

  def setup
    @tmp_dir = File.expand_path("../tmp", __dir__)
    FileUtils.mkdir_p(@tmp_dir)
    @out_path = File.join(@tmp_dir, "talk_demo_e2e.xlsx")
  end

  def teardown
    FileUtils.rm_f(@out_path)
  end

  def test_talk_demo_compiles_and_emits_expected_v2_sheets
    output, status = Open3.capture2e("ruby", BIN, "compile", DEMO, "-o", @out_path)
    assert status.success?, "CLI failed compiling talk_demo.rb: #{output}"

    assert File.exist?(@out_path), "xlsx not created at #{@out_path}"
    assert_equal "PK\x03\x04".b, File.binread(@out_path, 4), "output is not a zip file"

    workbook_xml, status = Open3.capture2("unzip", "-p", @out_path, "xl/workbook.xml")
    assert status.success?, "failed to read workbook.xml from xlsx"

    expected_tabs = [
      "VMStack",
      "irep_main",
      "irep_class Counter",
      "irep_Counter#initialize",
      "irep_Counter#bump",
      "irep_repeat",
      "CallStack",
      "_Registry",
      "ObjectHeap",
      "SymbolPool",
      "stdout"
    ]
    expected_tabs.each do |tab|
      assert_includes workbook_xml, %(name="#{tab}"), "workbook missing sheet tab #{tab.inspect}"
    end

    assert_match(/state="hidden"[^>]*name="_Registry"|name="_Registry"[^>]*state="hidden"/, workbook_xml,
                 "_Registry sheet should be hidden")

    full_xml, status = Open3.capture2("unzip", "-p", @out_path)
    assert status.success?, "failed to read xlsx contents"

    %w[irep_main REGISTERS STEPS :bump :repeat].each do |snippet|
      assert_includes full_xml, snippet, "xlsx missing expected content #{snippet.inspect}"
    end
  end

  def test_talk_demo_emits_v2_formulas_and_named_ranges
    output, status = Open3.capture2e("ruby", BIN, "compile", DEMO, "-o", @out_path)
    assert status.success?, "CLI failed compiling talk_demo.rb: #{output}"

    workbook_xml, status = Open3.capture2("unzip", "-p", @out_path, "xl/workbook.xml")
    assert status.success?

    %w[
      VMStack_addr VMStack_label VMStack_editable VMStack_returning
      CallStack_frame_id CallStack_irep CallStack_base
      Registry_IREPs Editable_R0
    ].each do |name|
      assert_match(/<definedName[^>]*name="#{Regexp.escape(name)}"/, workbook_xml,
                   "workbook missing defined name #{name}")
    end

    full_xml, status = Open3.capture2("unzip", "-p", @out_path)
    assert status.success?

    [
      "MATCH(MAX(CallStack_frame_id), CallStack_frame_id, 0)",
      "VLOOKUP(active_irep, Registry_IREPs",
      "INDIRECT(",
      "Editable_R",
      "HYPERLINK(",
      'ADDRESS(ROW(), 4, 4, TRUE, "ObjectHeap")'
    ].each do |snippet|
      assert_includes full_xml, snippet, "xlsx missing expected formula fragment #{snippet.inspect}"
    end
  end
end
