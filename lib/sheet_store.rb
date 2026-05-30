require "tmpdir"

module HumanRuby
  class LocalStore
    attr_reader :path

    def initialize(path)
      @path = path
    end

    def version
      File.mtime(@path)
    rescue Errno::ENOENT
      nil
    end

    def refresh; end

    def commit; end
  end

  class OneDriveStore
    attr_reader :path

    def initialize(graph, item_id, path: nil)
      @graph = graph
      @item_id = item_id
      @path = path || File.join(Dir.tmpdir, "human-ruby-#{sanitize(item_id)}.xlsx")
    end

    def version
      @graph.content_tag(@item_id)
    end

    def refresh
      @graph.download(@item_id, @path)
    end

    def commit
      @graph.update_content(@item_id, @path)
    end

    private

    def sanitize(id)
      id.gsub(/[^A-Za-z0-9_-]/, "")
    end
  end
end
