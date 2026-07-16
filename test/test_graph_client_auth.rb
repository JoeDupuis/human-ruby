require "minitest/autorun"
require "tmpdir"
require "stringio"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "human_ruby/graph_client"

class TestGraphClientAuth < Minitest::Test
  def build_client(interactive:, dir:)
    token_path = File.join(dir, "graph.json")
    File.write(token_path, JSON.generate(
      "access_token" => "expired", "refresh_token" => "dead",
      "expires_at" => Time.now.to_i - 10
    ))
    client = HumanRuby::GraphClient.new(token_path: token_path, io: StringIO.new, interactive: interactive)
    client.define_singleton_method(:token_request) { |_form| [400, { "error" => "invalid_grant" }] }
    client
  end

  def test_non_interactive_client_raises_instead_of_device_login_when_refresh_fails
    Dir.mktmpdir do |dir|
      client = build_client(interactive: false, dir: dir)
      error = assert_raises(HumanRuby::GraphClient::Error) { client.authenticate! }
      assert_equal "Joé needs to update the token for the Microsoft API", error.message
    end
  end

  def test_interactive_client_still_falls_back_to_device_login
    Dir.mktmpdir do |dir|
      client = build_client(interactive: true, dir: dir)
      reached_device_login = false
      client.define_singleton_method(:device_login) { reached_device_login = true }
      client.authenticate!
      assert reached_device_login, "interactive client should fall back to device login"
    end
  end
end
