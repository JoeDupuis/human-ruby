require "test_helper"

class ExtensionsDisabledTest < ActiveSupport::TestCase
  test "no kernel-level extensions are registered in the web app" do
    assert_empty HumanRuby::Extensions.entries
  end

  test "File.read specifically stays unregistered" do
    assert_nil HumanRuby::Extensions.lookup(receiver_class: "File", method: :read, arity: 1)
  end
end
