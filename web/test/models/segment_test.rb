require "test_helper"

class SegmentTest < ActiveSupport::TestCase
  test "claim_by flips open to claimed for the first caller only" do
    segment = make_segment(make_run)

    assert segment.claim_by("worker-a")
    assert_equal "claimed", segment.status
    assert_equal "worker-a", segment.claimant_id
    assert_not_nil segment.claimed_at

    assert_not segment.claim_by("worker-b")
    assert_equal "worker-a", segment.reload.claimant_id
  end

  test "claim_by does not steal a submitted segment" do
    segment = make_segment(make_run, status: "claimed", claimant_id: "worker-a", claimed_at: Time.current)
    segment.submit(outcome: "done")

    assert_not segment.claim_by("worker-b")
    assert_equal "submitted", segment.reload.status
  end

  test "in_pool scope only includes segments of pool runs" do
    pool_segment = make_segment(make_run(visibility: "pool"))
    private_segment = make_segment(make_run(visibility: "private"))

    tokens = Segment.in_pool.pluck(:token)
    assert_includes tokens, pool_segment.token
    assert_not_includes tokens, private_segment.token
  end

  test "concurrent claims: exactly one wins" do
    segment = make_segment(make_run)
    results = 4.times.map do |i|
      Thread.new { Segment.find(segment.id).claim_by("worker-#{i}") }
    end.map(&:value)

    assert_equal 1, results.count(true)
  end
end
