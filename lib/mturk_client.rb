require "rexml/document"
require "json"

module HumanRuby
  class MTurkClient
    class RequestRejected < StandardError; end

    SANDBOX_ENDPOINT = "https://mturk-requester-sandbox.us-east-1.amazonaws.com"
    PRODUCTION_ENDPOINT = "https://mturk-requester.us-east-1.amazonaws.com"
    WORKER_SANDBOX_URL = "https://workersandbox.mturk.com"
    WORKER_PRODUCTION_URL = "https://worker.mturk.com"
    REGION = "us-east-1"

    Answer = Struct.new(:outcome, :comment, keyword_init: true)
    CreatedHit = Struct.new(:hit_id, :hit_type_id, keyword_init: true)
    SkippedHit = Struct.new(:hit_id, :title, :error, keyword_init: true)
    FlushResult = Struct.new(:found, :deleted, :skipped, keyword_init: true)

    def self.parse_answer(xml)
      fields = answer_fields(xml)
      task = task_answers(fields["taskAnswers"])
      Answer.new(
        outcome: outcome_for(task["outcome"] || fields["outcome"]),
        comment: blank_to_nil(task["comment"] || fields["comment"])
      )
    end

    def self.task_answers(raw)
      return {} if raw.nil? || raw.to_s.strip.empty?

      parsed = JSON.parse(raw)
      parsed = parsed.first if parsed.is_a?(Array)
      parsed.is_a?(Hash) ? parsed : {}
    rescue JSON::ParserError
      {}
    end

    def self.answer_fields(xml)
      fields = {}
      return fields if xml.nil? || xml.to_s.strip.empty?

      doc = REXML::Document.new(xml.to_s)
      REXML::XPath.each(doc, "//*[local-name()='Answer']") do |answer|
        id = text_of(answer, "QuestionIdentifier")
        free = text_of(answer, "FreeText")
        fields[id] = free unless id.nil?
      end
      fields
    rescue REXML::ParseException
      {}
    end

    def self.text_of(answer, name)
      node = REXML::XPath.first(answer, "*[local-name()='#{name}']")
      node&.text
    end

    def self.outcome_for(value)
      if value.is_a?(Hash)
        return :stuck if truthy?(value["stuck"])
        return :done if truthy?(value["done"])

        return nil
      end

      case value.to_s.strip.downcase
      when "done" then :done
      when "stuck" then :stuck
      end
    end

    def self.truthy?(value)
      value == true || value.to_s.strip.downcase == "true"
    end

    def self.blank_to_nil(value)
      stripped = value.to_s.strip
      stripped.empty? ? nil : stripped
    end

    def initialize(sandbox: true, profile: nil, client: nil)
      @sandbox = sandbox
      @profile = profile
      @client = client || build_client
    end

    # Cheap authorization check (GetAccountBalance) so a bad profile / unlinked
    # requester account fails in ~2s instead of after the multi-minute measure.
    def preflight!
      balance
      true
    rescue StandardError => e
      raise unless mturk_service_error?(e)

      raise RequestRejected,
            "MTurk preflight failed (#{e.message.strip}). Check --aws-profile and that the account is a " \
            "registered MTurk #{@sandbox ? 'Sandbox ' : ''}Requester."
    end

    def create_hit(question:, title:, description:, reward:, assignment_duration:, lifetime:,
                   keywords: "human-ruby", auto_approval: 86_400)
      resp = @client.create_hit(
        title: title,
        description: description,
        question: question,
        reward: reward.to_s,
        assignment_duration_in_seconds: assignment_duration,
        lifetime_in_seconds: lifetime,
        auto_approval_delay_in_seconds: auto_approval,
        max_assignments: 1,
        keywords: keywords
      )
      CreatedHit.new(hit_id: resp.hit.hit_id, hit_type_id: resp.hit.hit_type_id)
    rescue StandardError => e
      raise unless mturk_service_error?(e)

      raise RequestRejected,
            "MTurk rejected the HIT (#{e.message.strip}). Reward attempted: $#{reward}. " \
            "Unapproved/sandbox requester accounts cap the per-HIT reward — if that's more than a few dollars, " \
            "lower --hourly-rate (or --steps) for testing, or get your requester account approved."
    end

    def worker_preview_url(hit_type_id)
      return nil if hit_type_id.nil?

      base = @sandbox ? WORKER_SANDBOX_URL : WORKER_PRODUCTION_URL
      "#{base}/mturk/preview?groupId=#{hit_type_id}"
    end

    def hit(hit_id)
      @client.get_hit(hit_id: hit_id).hit
    end

    def assignments(hit_id, statuses: %w[Submitted Approved Rejected])
      @client.list_assignments_for_hit(hit_id: hit_id, assignment_statuses: statuses).assignments
    end

    def submitted_assignment(hit_id)
      assignments(hit_id, statuses: %w[Submitted]).first
    end

    def approve(assignment_id, feedback: nil)
      @client.approve_assignment(assignment_id: assignment_id, requester_feedback: feedback)
      true
    end

    def expire(hit_id)
      @client.update_expiration_for_hit(hit_id: hit_id, expire_at: Time.at(0))
      true
    end

    def delete(hit_id)
      @client.delete_hit(hit_id: hit_id)
      true
    end

    def balance
      @client.get_account_balance.available_balance
    end

    def list_hits
      hits = []
      token = nil
      loop do
        resp = @client.list_hits(max_results: 100, next_token: token)
        hits.concat(resp.hits)
        token = resp.next_token
        break if token.nil? || resp.hits.empty?
      end
      hits
    end

    # Expire every HIT on the account, approve any submitted assignments so
    # the HITs become deletable, then delete them. HITs a worker still holds
    # can't be deleted and land in the result's `skipped` list.
    def flush!(out: nil)
      hits = list_hits
      out&.puts "human-ruby: found #{hits.length} HIT(s) on the #{@sandbox ? 'sandbox' : 'PRODUCTION'} account"
      deleted = 0
      skipped = []
      hits.each do |hit|
        flush_expire(hit, out)
        flush_approve_submitted(hit, out)
        if flush_delete(hit, out, skipped)
          deleted += 1
          out&.puts "human-ruby: deleted #{hit.hit_id} (was #{hit.hit_status}) — #{hit.title}"
        end
      end
      FlushResult.new(found: hits.length, deleted: deleted, skipped: skipped)
    end

    private

    def flush_expire(hit, out)
      expire(hit.hit_id)
    rescue StandardError => e
      raise unless mturk_service_error?(e)

      out&.puts "human-ruby: expire failed for #{hit.hit_id}: #{e.message.strip}"
    end

    def flush_approve_submitted(hit, out)
      assignments(hit.hit_id, statuses: %w[Submitted]).each do |a|
        approve(a.assignment_id)
        out&.puts "human-ruby: approved assignment #{a.assignment_id} on #{hit.hit_id}"
      end
    rescue StandardError => e
      raise unless mturk_service_error?(e)

      out&.puts "human-ruby: assignment check failed for #{hit.hit_id}: #{e.message.strip}"
    end

    def flush_delete(hit, out, skipped)
      delete(hit.hit_id)
      true
    rescue StandardError => e
      raise unless mturk_service_error?(e)

      skipped << SkippedHit.new(hit_id: hit.hit_id, title: hit.title, error: e.message.strip)
      out&.puts "human-ruby: SKIPPED #{hit.hit_id} (#{hit.hit_status}): #{e.message.strip}"
      false
    end

    def mturk_service_error?(error)
      defined?(Aws::MTurk::Errors::ServiceError) && error.is_a?(Aws::MTurk::Errors::ServiceError)
    end

    def build_client
      require "aws-sdk-mturk"
      options = { region: REGION, endpoint: @sandbox ? SANDBOX_ENDPOINT : PRODUCTION_ENDPOINT }
      options[:profile] = @profile if @profile
      Aws::MTurk::Client.new(**options)
    rescue LoadError
      raise "human-ruby: --mturk needs the aws-sdk-mturk gem (run `bundle install`)"
    end
  end
end
