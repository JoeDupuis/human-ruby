require "minitest/autorun"
require "json"
require "fileutils"
require "time"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "trace_store"

class TestTraceStore < Minitest::Test
  def setup
    @root = File.join(File.expand_path("../tmp", __dir__), "trace-#{Process.pid}-#{rand(1_000_000)}")
    FileUtils.mkdir_p(@root)
    @sheet = File.join(@root, "filled.xlsx")
    File.binwrite(@sheet, "PK\x03\x04 sheet bytes")
  end

  def teardown
    FileUtils.rm_rf(@root)
  end

  def store
    HumanRuby::TraceStore.new("abc123", dir: File.join(@root, "traces"))
  end

  def test_record_copies_the_sheet_and_writes_a_manifest
    s = store
    path = s.record(
      segment: 1, dispatch_id: "D1", sheet_path: @sheet,
      manifest: { worker_id: "W1", exit_code: "stdin", stdin_given: true, outcome: nil, comment: nil }
    )

    assert_equal File.join(@root, "traces", "run-abc123", "seg-1-D1.xlsx"), path
    assert File.exist?(path), "the filled sheet is copied into the run dir"
    assert_equal File.binread(@sheet), File.binread(path), "copy is byte-identical"

    manifest = JSON.parse(File.read(s.manifest_path))
    assert_equal "abc123", manifest["run_id"]
    assert_equal 1, manifest["segments"].length
    seg = manifest["segments"].first
    assert_equal 1, seg["segment"]
    assert_equal "D1", seg["dispatch_id"]
    assert_equal "seg-1-D1.xlsx", seg["sheet"]
    assert_equal "W1", seg["worker_id"]
    assert_equal "stdin", seg["exit_code"]
    assert_equal true, seg["stdin_given"]
  end

  def test_record_appends_each_segment_to_the_same_manifest
    s = store
    s.record(segment: 1, dispatch_id: "D1", sheet_path: @sheet, manifest: { worker_id: "W1" })
    s.record(segment: 2, dispatch_id: "D2", sheet_path: @sheet, manifest: { worker_id: "W2" })

    manifest = JSON.parse(File.read(s.manifest_path))
    assert_equal 2, manifest["segments"].length
    assert_equal %w[D1 D2], manifest["segments"].map { |e| e["dispatch_id"] }
    assert_equal %w[seg-1-D1.xlsx seg-2-D2.xlsx], manifest["segments"].map { |e| e["sheet"] }
    assert(manifest["segments"].all? { |e| File.exist?(File.join(s.run_dir, e["sheet"])) })
  end

  def test_record_serializes_time_stamps_as_iso8601
    s = store
    s.record(
      segment: 1, dispatch_id: "D1", sheet_path: @sheet,
      manifest: { accepted_at: Time.at(1000), submitted_at: Time.at(2000) }
    )
    seg = JSON.parse(File.read(s.manifest_path))["segments"].first
    assert_equal Time.at(1000).iso8601, seg["accepted_at"]
    assert_equal Time.at(2000).iso8601, seg["submitted_at"]
  end

  def test_record_creates_the_run_directory_if_missing
    s = store
    refute Dir.exist?(s.run_dir), "run dir does not exist yet"
    s.record(segment: 1, dispatch_id: "D1", sheet_path: @sheet, manifest: {})
    assert Dir.exist?(s.run_dir), "record creates the run dir as needed"
  end
end
