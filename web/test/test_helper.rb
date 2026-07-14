ENV["RAILS_ENV"] ||= "test"
require_relative "../config/environment"
require "rails/test_help"

Dir[Rails.root.join("test", "support", "**", "*.rb")].sort.each { |f| require f }

module ActiveSupport
  class TestCase
    # Run tests in parallel with specified workers
    parallelize(workers: :number_of_processors)

    # Setup all fixtures in test/fixtures/*.yml for all tests in alphabetical order.
    fixtures :all

    def make_run(visibility: "private", source: "puts 1", segment_steps: 0, owner_id: "owner-1",
                 status: "queued", name: "test program")
      Run.create!(name: name, source: source, visibility: visibility, segment_steps: segment_steps,
                  owner_id: owner_id, status: status)
    end

    def make_segment(run, position: 1, status: "open", **attrs)
      run.segments.create!(
        position: position, status: status, dispatch_id: SecureRandom.uuid,
        edit_url: "https://example.test/edit/#{SecureRandom.hex(4)}",
        item_id: "item-#{SecureRandom.hex(4)}", permission_id: "perm-#{SecureRandom.hex(4)}",
        **attrs
      )
    end
  end
end
