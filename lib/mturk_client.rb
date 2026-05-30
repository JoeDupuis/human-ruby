module HumanRuby
  class MTurkClient
    SANDBOX_ENDPOINT = "https://mturk-requester-sandbox.us-east-1.amazonaws.com".freeze
    PRODUCTION_ENDPOINT = "https://mturk-requester.us-east-1.amazonaws.com".freeze
    REGION = "us-east-1".freeze

    def initialize(sandbox: true, profile: nil, client: nil)
      @sandbox = sandbox
      @profile = profile
      @client = client || build_client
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
      resp.hit.hit_id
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

    private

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
