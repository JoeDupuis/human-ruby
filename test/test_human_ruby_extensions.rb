require "minitest/autorun"
require "human_ruby/extensions"

class TestHumanRubyExtensions < Minitest::Test
  # Each test runs inside Extensions.synchronize so the registry stays
  # consistent across the bin/test runner's intra-class threads — and
  # across parallel-fork siblings that share the same Ruby process via
  # the runner's `mt_cpu` worker pool. Snapshot/restore guards the
  # stock entries (if any test class above already required the
  # extensions dir) so we don't leak `clear!` into other classes.
  # Wrap each test (setup + body + teardown) in the registry mutex so
  # racing threads in other classes (e.g. the watcher tests doing
  # lookup) see a coherent state instead of the mid-clear hole.
  def run
    HumanRuby::Extensions.synchronize do
      @saved_entries = HumanRuby::Extensions.entries.dup
      HumanRuby::Extensions.clear!
      begin
        super
      ensure
        HumanRuby::Extensions.clear!
        @saved_entries.each do |e|
          HumanRuby::Extensions.register(
            receiver: e.receiver, method: e.method,
            arity: e.arity, returns: e.returns, &e.handler
          )
        end
      end
    end
  end

  def test_register_and_lookup_by_receiver_method_arity
    HumanRuby::Extensions.register(receiver: "File", method: :read, arity: 1) { |args| "got #{args[0]}" }
    entry = HumanRuby::Extensions.lookup(receiver_class: "File", method: :read, arity: 1)
    refute_nil entry
    assert_equal "File", entry.receiver
    assert_equal :read, entry.method
    assert_equal 1, entry.arity
    assert_equal :string, entry.returns
    assert_equal "File.read", entry.kind
    assert_equal "got hi", entry.handler.call(["hi"])
  end

  def test_lookup_normalizes_string_and_symbol_inputs
    HumanRuby::Extensions.register(receiver: :File, method: "read", arity: 1) { |_| "x" }
    assert HumanRuby::Extensions.lookup(receiver_class: "File", method: :read, arity: 1)
    assert HumanRuby::Extensions.lookup(receiver_class: :File, method: "read", arity: 1)
  end

  def test_lookup_returns_nil_for_unknown_key
    HumanRuby::Extensions.register(receiver: "File", method: :read, arity: 1) { |_| nil }
    assert_nil HumanRuby::Extensions.lookup(receiver_class: "File", method: :read, arity: 2)
    assert_nil HumanRuby::Extensions.lookup(receiver_class: "File", method: :write, arity: 1)
    assert_nil HumanRuby::Extensions.lookup(receiver_class: "IO", method: :read, arity: 1)
  end

  def test_re_registering_same_key_overrides
    HumanRuby::Extensions.register(receiver: "File", method: :read, arity: 1) { |_| "first" }
    HumanRuby::Extensions.register(receiver: "File", method: :read, arity: 1) { |_| "second" }
    entry = HumanRuby::Extensions.lookup(receiver_class: "File", method: :read, arity: 1)
    assert_equal "second", entry.handler.call([])
    assert_equal 1, HumanRuby::Extensions.entries.length
  end

  def test_by_kind_finds_entry_by_dotted_name
    HumanRuby::Extensions.register(receiver: "File", method: :read, arity: 1) { |_| nil }
    HumanRuby::Extensions.register(receiver: "ENV", method: :fetch, arity: 1) { |_| nil }
    assert_equal :read, HumanRuby::Extensions.by_kind("File.read").method
    assert_equal :fetch, HumanRuby::Extensions.by_kind("ENV.fetch").method
    assert_nil HumanRuby::Extensions.by_kind("File.write")
  end

  def test_clear_empties_registry
    HumanRuby::Extensions.register(receiver: "File", method: :read, arity: 1) { |_| nil }
    refute_empty HumanRuby::Extensions.entries
    HumanRuby::Extensions.clear!
    assert_empty HumanRuby::Extensions.entries
  end

  def test_register_requires_a_handler_block
    err = assert_raises(ArgumentError) do
      HumanRuby::Extensions.register(receiver: "File", method: :read, arity: 1)
    end
    assert_match(/handler/, err.message)
  end

  def test_register_rejects_unknown_returns
    err = assert_raises(ArgumentError) do
      HumanRuby::Extensions.register(receiver: "File", method: :read, arity: 1, returns: :array) { |_| nil }
    end
    assert_match(/returns/, err.message)
  end

  def test_register_rejects_non_integer_arity
    err = assert_raises(ArgumentError) do
      HumanRuby::Extensions.register(receiver: "File", method: :read, arity: :splat) { |_| nil }
    end
    assert_match(/arity/, err.message)
  end

  def test_register_rejects_negative_arity
    assert_raises(ArgumentError) do
      HumanRuby::Extensions.register(receiver: "File", method: :read, arity: -1) { |_| nil }
    end
  end
end
