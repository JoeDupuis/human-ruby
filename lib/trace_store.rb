require "json"
require "fileutils"

module HumanRuby
  class TraceStore
    DEFAULT_DIR = "traces".freeze

    attr_reader :run_id, :run_dir

    def initialize(run_id, dir: DEFAULT_DIR)
      @run_id = run_id
      @run_dir = File.join(dir, "run-#{run_id}")
      @segments = []
    end

    def record(segment:, dispatch_id:, sheet_path:, manifest: {})
      FileUtils.mkdir_p(@run_dir)
      trace_name = "seg-#{segment}-#{dispatch_id}.xlsx"
      trace_path = File.join(@run_dir, trace_name)
      FileUtils.cp(sheet_path, trace_path) if sheet_path && File.exist?(sheet_path)
      @segments << build_entry(segment, dispatch_id, trace_name, manifest)
      write_manifest
      trace_path
    end

    def manifest_path
      File.join(@run_dir, "manifest.json")
    end

    private

    def build_entry(segment, dispatch_id, sheet, manifest)
      {
        "segment" => segment,
        "dispatch_id" => dispatch_id,
        "sheet" => sheet,
        "worker_id" => manifest[:worker_id],
        "accepted_at" => stamp(manifest[:accepted_at]),
        "submitted_at" => stamp(manifest[:submitted_at]),
        "exit_code" => manifest[:exit_code],
        "stdin_given" => manifest[:stdin_given],
        "outcome" => manifest[:outcome],
        "comment" => manifest[:comment]
      }
    end

    def stamp(value)
      return nil if value.nil?
      value.respond_to?(:iso8601) ? value.iso8601 : value.to_s
    end

    def write_manifest
      payload = { "run_id" => @run_id, "segments" => @segments }
      File.write(manifest_path, JSON.pretty_generate(payload))
    end
  end
end
