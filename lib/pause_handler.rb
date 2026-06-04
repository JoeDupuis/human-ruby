require "json"
require "open3"
require_relative "human_ruby/extensions"

module HumanRuby
  class PauseHandler
    WRITER_SCRIPT = File.join(File.expand_path("..", __FILE__), "spreadsheet_writer.py")
    EXTENSION_WRITER_SCRIPT = File.join(File.expand_path("..", __FILE__), "extension_response_writer.py")

    Result = Struct.new(:ok, :error, keyword_init: true)

    def write_stdin(path, line)
      run(WRITER_SCRIPT, JSON.generate(path: path, line: line))
    end

    # Prepare a submitted sheet to seed the NEXT fixed-size segment: clear the
    # `segment` sentinel out of Exit_code and advance Segment_base_fid to the
    # work-odometer reading at this boundary, so the next worker starts a fresh
    # frame budget and doesn't reopen onto the "submit" landing.
    def prepare_segment_seed(path, base_fid)
      run(WRITER_SCRIPT, JSON.generate(path: path, segment_base_fid: base_fid.to_i))
    end

    def dispatch_extension(kind, args_str)
      return ["", "watcher: no extension request recorded in the workbook"] if kind.nil? || kind.to_s.empty?

      entry = HumanRuby::Extensions.by_kind(kind.to_s)
      return ["", "no registered extension for kind=#{kind.inspect} (load it with -r)"] if entry.nil?

      args = args_str.to_s.empty? ? [] : args_str.to_s.split("|", -1)
      begin
        result = entry.handler.call(args)
        [result.nil? ? "" : result.to_s, ""]
      rescue StandardError => e
        ["", "#{e.class}: #{e.message}"]
      end
    end

    def write_extension(path, response, error)
      run(EXTENSION_WRITER_SCRIPT, JSON.generate(path: path, response: response, error: error))
    end

    private

    def run(script, payload)
      output, status = Open3.capture2("python3", script, stdin_data: payload, err: File::NULL)
      return Result.new(ok: false, error: "writer process failed: #{output}") unless status.success?

      parsed = parse(output)
      return Result.new(ok: true, error: nil) if parsed && parsed["ok"]

      Result.new(ok: false, error: (parsed && parsed["error"]) || output)
    end

    def parse(output)
      JSON.parse(output)
    rescue JSON::ParserError
      nil
    end
  end
end
