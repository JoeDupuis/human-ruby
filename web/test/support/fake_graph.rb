class FakeGraph
  attr_reader :revoked, :uploads

  def initialize(dir:)
    @dir = dir
    @uploads = {}
    @revoked = []
    @tags = Hash.new(0)
    FileUtils.mkdir_p(dir)
  end

  def provision_copy(local_path, folder: nil, name: nil)
    item_id = "item-#{@uploads.size + 1}"
    stored = File.join(@dir, "#{item_id}.xlsx")
    FileUtils.cp(local_path, stored)
    @uploads[item_id] = stored
    { item_id: item_id, url: "https://example.test/edit/#{item_id}", permission_id: "perm-#{item_id}" }
  end

  def download(item_id, path)
    FileUtils.cp(@uploads.fetch(item_id), path)
  end

  def content_tag(item_id)
    (@tags[item_id] += 1).to_s
  end

  def revoke(item_id, permission_id)
    @revoked << [item_id, permission_id]
  end
end
