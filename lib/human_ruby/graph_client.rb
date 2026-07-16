require "net/http"
require "json"
require "uri"
require "fileutils"
require "securerandom"
require "time"

module HumanRuby
  class GraphClient
    class Error < StandardError
      attr_reader :code
      def initialize(message, code = nil)
        super(message)
        @code = code
      end
    end

    AUTH_HOST = "https://login.microsoftonline.com".freeze
    GRAPH = "https://graph.microsoft.com/v1.0".freeze
    DEFAULT_CLIENT_ID = "14d82eec-204b-4c2f-b7e8-296a70dab67e".freeze
    SCOPE = "Files.ReadWrite offline_access openid profile".freeze
    XLSX_MIME = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet".freeze
    METHODS = {
      get: Net::HTTP::Get, put: Net::HTTP::Put,
      post: Net::HTTP::Post, delete: Net::HTTP::Delete
    }.freeze

    def self.default_token_path
      File.join(Dir.home, ".config", "human-ruby", "graph.json")
    end

    def initialize(client_id: ENV["GRAPH_CLIENT_ID"] || DEFAULT_CLIENT_ID,
                   tenant: ENV["GRAPH_TENANT"] || "common",
                   token_path: GraphClient.default_token_path,
                   io: $stderr, interactive: true)
      @client_id = client_id
      @tenant = tenant
      @token_path = token_path
      @io = io
      @interactive = interactive
      @token = load_token
    end

    def authenticate!
      access_token
      self
    end

    def authenticated?
      token_valid? || !(@token && @token["refresh_token"]).nil?
    end

    def upload(local_path, remote_name, folder: nil)
      ensure_folder(folder)
      prefix = (folder && !folder.empty?) ? "#{encode(folder)}/" : ""
      data = File.binread(local_path)
      res = request(:put, "/me/drive/root:/#{prefix}#{encode(remote_name)}:/content",
                    raw: data, content_type: XLSX_MIME)
      JSON.parse(res.body).fetch("id")
    end

    def ensure_folder(folder)
      return if folder.nil? || folder.empty?
      return if folder_exists?(folder)
      request(:post, "/me/drive/root/children",
              json: { name: folder, folder: {}, "@microsoft.graph.conflictBehavior" => "fail" })
      nil
    rescue Error => e
      raise unless e.code == 409
      nil
    end

    def folder_exists?(folder)
      request(:get, "/me/drive/root:/#{encode(folder)}")
      true
    rescue Error => e
      return false if e.code == 404
      raise
    end

    def delete_item(item_id)
      request(:delete, "/me/drive/items/#{item_id}")
      true
    end

    def update_content(item_id, local_path)
      data = File.binread(local_path)
      request(:put, "/me/drive/items/#{item_id}/content", raw: data, content_type: XLSX_MIME)
      true
    end

    def download(item_id, local_path)
      res = request(:get, "/me/drive/items/#{item_id}/content", redirect: :return)
      location = res["location"]
      bytes = location ? follow(location) : res.body
      File.binwrite(local_path, bytes)
      local_path
    end

    def content_tag(item_id)
      res = request(:get, "/me/drive/items/#{item_id}?select=cTag")
      JSON.parse(res.body)["cTag"]
    end

    def list_children(path = "root")
      res = request(:get, "/me/drive/#{path}/children?select=id,name,lastModifiedDateTime")
      JSON.parse(res.body)["value"]
    end

    def permissions(item_id)
      res = request(:get, "/me/drive/items/#{item_id}/permissions")
      JSON.parse(res.body)["value"]
    end

    def provision_copy(local_path, folder: nil, name: nil)
      remote_name = name || "human-ruby-#{SecureRandom.hex(8)}.xlsx"
      item_id = upload(local_path, remote_name, folder: folder)
      link = create_link(item_id)
      { item_id: item_id, url: link[:url], permission_id: link[:permission_id] }
    end

    def create_link(item_id)
      res = request(:post, "/me/drive/items/#{item_id}/createLink",
                    json: { type: "edit", scope: "anonymous" })
      data = JSON.parse(res.body)
      { url: data.dig("link", "webUrl"), permission_id: data.fetch("id") }
    end

    def revoke(item_id, permission_id)
      request(:delete, "/me/drive/items/#{item_id}/permissions/#{permission_id}")
      true
    end

    private

    def access_token
      refresh_or_login unless token_valid?
      @token.fetch("access_token")
    end

    def token_valid?
      return false unless @token && @token["access_token"]
      @token["expires_at"].to_i - 60 > Time.now.to_i
    end

    def refresh_or_login
      return if @token && @token["refresh_token"] && refresh
      unless @interactive
        raise Error, "Joé needs to update the token for the Microsoft API"
      end
      device_login
    end

    def refresh
      code, body = token_request(
        "grant_type" => "refresh_token",
        "refresh_token" => @token["refresh_token"],
        "client_id" => @client_id,
        "scope" => SCOPE
      )
      return false unless code == 200
      store_token(body)
      true
    end

    def device_login
      code, body = form_post("#{AUTH_HOST}/#{@tenant}/oauth2/v2.0/devicecode",
                             "client_id" => @client_id, "scope" => SCOPE)
      raise Error, "device code request failed (#{code}): #{body}" unless code == 200

      @io.puts
      @io.puts body["message"]
      @io.puts
      @io.flush

      device_code = body["device_code"]
      interval = (body["interval"] || 5).to_i
      deadline = Time.now + (body["expires_in"] || 900).to_i

      loop do
        sleep interval
        raise Error, "device code expired before sign-in" if Time.now > deadline
        c, b = token_request(
          "grant_type" => "urn:ietf:params:oauth:grant-type:device_code",
          "client_id" => @client_id,
          "device_code" => device_code
        )
        return store_token(b) if c == 200
        case b["error"]
        when "authorization_pending" then next
        when "slow_down" then interval += 5
        else raise Error, "sign-in failed: #{b}"
        end
      end
    end

    def store_token(body)
      refresh_token = body["refresh_token"] || (@token && @token["refresh_token"])
      @token = {
        "access_token" => body.fetch("access_token"),
        "refresh_token" => refresh_token,
        "expires_at" => Time.now.to_i + body.fetch("expires_in", 3600).to_i
      }
      persist_token
    end

    def persist_token
      dir = File.dirname(@token_path)
      FileUtils.mkdir_p(dir)
      File.chmod(0o700, dir)
      File.write(@token_path, JSON.pretty_generate(@token))
      File.chmod(0o600, @token_path)
    rescue SystemCallError => e
      @io.puts "human-ruby: warning: could not cache the Graph token (#{e.message}); you'll sign in again next run"
      nil
    end

    def load_token
      return nil unless File.exist?(@token_path)
      JSON.parse(File.read(@token_path))
    rescue JSON::ParserError
      nil
    end

    def token_request(form)
      form_post("#{AUTH_HOST}/#{@tenant}/oauth2/v2.0/token", form)
    end

    def form_post(url, form)
      res = Net::HTTP.post_form(URI(url), form)
      [res.code.to_i, parse_json(res.body)]
    end

    def request(method, path, json: nil, raw: nil, content_type: nil, redirect: :raise)
      uri = URI("#{GRAPH}#{path}")
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true
      req = METHODS.fetch(method).new(uri)
      req["Authorization"] = "Bearer #{access_token}"
      if raw
        req["Content-Type"] = content_type if content_type
        req.body = raw
      elsif json
        req["Content-Type"] = "application/json"
        req.body = JSON.generate(json)
      end

      res = http.request(req)
      return res if res.is_a?(Net::HTTPSuccess)
      return res if redirect == :return && res.is_a?(Net::HTTPRedirection)
      raise Error.new("Graph #{method.to_s.upcase} #{path} -> #{res.code}: #{res.body}", res.code.to_i)
    end

    def follow(location)
      uri = URI(location)
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = (uri.scheme == "https")
      http.request(Net::HTTP::Get.new(uri)).body
    end

    def parse_json(str)
      JSON.parse(str)
    rescue JSON::ParserError
      {}
    end

    def encode(name)
      URI::DEFAULT_PARSER.escape(name)
    end
  end
end
