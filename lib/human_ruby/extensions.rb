module HumanRuby
  module Extensions
    Entry = Struct.new(:receiver, :method, :arity, :returns, :handler, keyword_init: true) do
      def kind
        "#{receiver}.#{method}"
      end
    end

    VALID_RETURNS = %i[string integer boolean nil].freeze

    @entries = {}
    @mutex = Mutex.new

    # Run the block holding the registry mutex. Other threads block on
    # register/lookup/by_kind/entries/clear! / synchronize until the
    # block returns. Used by tests that need to do
    # clear!-register-assert atomically (the bin/test runner threads
    # tests within a class; without this the unit test's clear! races
    # with another class's lookup if both end up in the same fork).
    def self.synchronize(&block)
      @mutex.owned? ? block.call : @mutex.synchronize(&block)
    end

    def self.register(receiver:, method:, arity:, returns: :string, &handler)
      raise ArgumentError, "handler block required" unless handler
      raise ArgumentError, "returns must be one of #{VALID_RETURNS.inspect}" \
        unless VALID_RETURNS.include?(returns)
      raise ArgumentError, "arity must be a non-negative Integer (splat/kw deferred)" \
        unless arity.is_a?(Integer) && arity >= 0
      entry = Entry.new(
        receiver: receiver.to_s,
        method: method.to_sym,
        arity: arity,
        returns: returns,
        handler: handler
      )
      synchronize { @entries[[entry.receiver, entry.method, entry.arity]] = entry }
    end

    def self.lookup(receiver_class:, method:, arity:)
      synchronize { @entries[[receiver_class.to_s, method.to_sym, arity]] }
    end

    def self.by_kind(kind)
      synchronize { @entries.values.find { |e| e.kind == kind } }
    end

    def self.entries
      synchronize { @entries.values }
    end

    def self.clear!
      synchronize { @entries.clear }
    end
  end
end
