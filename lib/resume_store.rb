require "json"
require "fileutils"
require "digest"
require_relative "trace_store"

module HumanRuby
  class ResumeStore
    CHECKPOINT_SHEET = "checkpoint.xlsx".freeze
    MANIFEST = "resume.json".freeze

    Checkpoint = Struct.new(:run_id, :next_segment, :stdin_consumed, :sheet_path, :source_id,
                            keyword_init: true)

    attr_reader :run_id, :run_dir

    def self.source_id(source_path)
      return nil if source_path.nil? || source_path.empty?

      Digest::SHA256.hexdigest(File.binread(source_path))
    rescue SystemCallError
      nil
    end

    def self.load(run_id, dir: TraceStore::DEFAULT_DIR)
      new(run_id, dir: dir).load
    end

    def initialize(run_id, dir: TraceStore::DEFAULT_DIR)
      @run_id = run_id
      @run_dir = File.join(dir, "run-#{run_id}")
    end

    def checkpoint(next_segment:, stdin_consumed:, sheet_path:, source_id:)
      FileUtils.mkdir_p(@run_dir)
      adopt_sheet(sheet_path)
      payload = {
        "run_id" => @run_id,
        "next_segment" => next_segment,
        "stdin_consumed" => stdin_consumed,
        "sheet" => CHECKPOINT_SHEET,
        "source_id" => source_id
      }
      File.write(manifest_path, JSON.pretty_generate(payload))
      checkpoint_sheet_path
    end

    def load
      raise "human-ruby: no resume manifest at #{manifest_path}" unless File.exist?(manifest_path)

      data = JSON.parse(File.read(manifest_path))
      Checkpoint.new(
        run_id: data["run_id"],
        next_segment: data["next_segment"].to_i,
        stdin_consumed: data["stdin_consumed"].to_i,
        sheet_path: File.join(@run_dir, data["sheet"] || CHECKPOINT_SHEET),
        source_id: data["source_id"]
      )
    end

    def manifest_path
      File.join(@run_dir, MANIFEST)
    end

    def checkpoint_sheet_path
      File.join(@run_dir, CHECKPOINT_SHEET)
    end

    private

    def adopt_sheet(sheet_path)
      return unless sheet_path && File.exist?(sheet_path)

      dest = checkpoint_sheet_path
      return if File.expand_path(sheet_path) == File.expand_path(dest)

      FileUtils.cp(sheet_path, dest)
    end
  end
end
