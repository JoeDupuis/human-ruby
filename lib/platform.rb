module HumanRuby
  DispatchResult = Struct.new(
    :dispatch_id, :sheet_path, :worker_id, :accepted_at, :submitted_at,
    :outcome, :comment,
    keyword_init: true
  )

  module Platform
    def post(dispatch_id:, seed_path: nil, reward: nil, estimated_minutes: nil)
      raise NotImplementedError, "#{self.class}#post"
    end

    def await(handle)
      raise NotImplementedError, "#{self.class}#await"
    end

    def settle(handle)
      raise NotImplementedError, "#{self.class}#settle"
    end

    def teardown
      raise NotImplementedError, "#{self.class}#teardown"
    end
  end
end
