require "minitest/autorun"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "human_ruby/graph_client"

class TestGraphClientCopy < Minitest::Test
  class FakeGraph < HumanRuby::GraphClient
    attr_reader :uploads, :links

    def initialize
      @uploads = []
      @links = []
      @next = 0
    end

    def upload(local_path, remote_name, folder: nil)
      @next += 1
      @uploads << [local_path, remote_name, folder]
      "ITEM#{@next}"
    end

    def create_link(item_id)
      @links << item_id
      { url: "https://edit/#{item_id}", permission_id: "perm-#{item_id}" }
    end
  end

  def test_provision_copy_uploads_a_fresh_named_item_and_mints_a_link
    graph = FakeGraph.new
    copy = graph.provision_copy("/tmp/prog.xlsx", folder: "human-ruby")

    assert_equal "ITEM1", copy[:item_id]
    assert_equal "https://edit/ITEM1", copy[:url]
    assert_equal "perm-ITEM1", copy[:permission_id]
    assert_equal 1, graph.uploads.length
    assert_equal "/tmp/prog.xlsx", graph.uploads.first[0]
    assert_equal "human-ruby", graph.uploads.first[2]
    assert_match(/\Ahuman-ruby-[0-9a-f]+\.xlsx\z/, graph.uploads.first[1], "uploads under a fresh unique name")
    assert_equal ["ITEM1"], graph.links
  end

  def test_each_provision_copy_uses_a_distinct_remote_name
    graph = FakeGraph.new
    graph.provision_copy("/tmp/prog.xlsx", folder: "human-ruby")
    graph.provision_copy("/tmp/prog.xlsx", folder: "human-ruby")
    names = graph.uploads.map { |u| u[1] }
    assert_equal names.uniq.length, names.length, "copies never collide on name"
  end

  def test_provision_copy_honors_an_explicit_name
    graph = FakeGraph.new
    graph.provision_copy("/tmp/prog.xlsx", name: "fixed.xlsx")
    assert_equal "fixed.xlsx", graph.uploads.first[1]
  end
end
