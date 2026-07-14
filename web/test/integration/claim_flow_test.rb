require "test_helper"

class ClaimFlowTest < ActionDispatch::IntegrationTest
  test "claiming reveals the link to the claimant only, exactly once" do
    segment = make_segment(make_run(visibility: "pool"))

    alice = open_session
    bob = open_session

    alice.get segment_path(segment)
    assert_includes alice.response.body, "Claim this program"
    assert_not_includes alice.response.body, segment.edit_url

    alice.post claim_segment_path(segment)
    alice.follow_redirect!
    assert_includes alice.response.body, segment.edit_url

    bob.get segment_path(segment)
    assert_includes bob.response.body, "already claimed"
    assert_not_includes bob.response.body, segment.edit_url

    bob.post claim_segment_path(segment)
    bob.follow_redirect!
    assert_includes bob.response.body, "already claimed by someone else"
    assert_equal "claimed", segment.reload.status
  end

  test "only the claimant can complete a segment" do
    segment = make_segment(make_run(visibility: "pool"))

    alice = open_session
    bob = open_session

    alice.post claim_segment_path(segment)

    bob.post complete_segment_path(segment), params: { outcome: "done" }
    assert_equal 302, bob.response.status
    assert_equal "claimed", segment.reload.status

    alice.post complete_segment_path(segment), params: { outcome: "done", comment: "neat" }
    segment.reload
    assert_equal "submitted", segment.status
    assert_equal "done", segment.outcome
    assert_equal "neat", segment.comment
  end

  test "completing an already-settled task redirects instead of dead-ending" do
    segment = make_segment(make_run(visibility: "pool"), status: "settled",
                           claimant_id: "worker-a", claimed_at: Time.current, outcome: "done")

    post complete_segment_path(segment), params: { outcome: "done" }
    assert_redirected_to segment_path(segment)
    assert_equal "settled", segment.reload.status
  end

  test "task page carries the live-refresh safety net while unfinished" do
    segment = make_segment(make_run(visibility: "pool"))

    get segment_path(segment)
    assert_includes response.body, 'data-controller="poll-refresh"'

    segment.update!(status: "settled")
    get segment_path(segment)
    assert_not_includes response.body, 'data-controller="poll-refresh"'
  end

  test "pool page only lists tasks waiting to be claimed" do
    open_segment = make_segment(make_run(visibility: "pool", name: "open one"))
    claimed = make_segment(make_run(visibility: "pool", name: "claimed one"),
                           status: "claimed", claimant_id: "w", claimed_at: Time.current)
    settled = make_segment(make_run(visibility: "pool", name: "settled one"), status: "settled")

    get pool_path
    assert_includes response.body, segment_path(open_segment)
    assert_not_includes response.body, segment_path(claimed)
    assert_not_includes response.body, segment_path(settled)
    assert_not_includes response.body, "claimed one"
    assert_not_includes response.body, "settled one"
  end

  test "pool page lists pool runs by name, not source, and hides private ones" do
    pool_segment = make_segment(make_run(visibility: "pool", name: "marco polo", source: %(puts "secret src")))
    private_segment = make_segment(make_run(visibility: "private", name: "hidden"))

    get pool_path
    assert_includes response.body, segment_path(pool_segment)
    assert_includes response.body, "marco polo"
    assert_not_includes response.body, "secret src"
    assert_not_includes response.body, segment_path(private_segment)
    assert_not_includes response.body, "hidden"
    assert_not_includes response.body, pool_segment.edit_url
  end

  test "segment page shows the program being run" do
    segment = make_segment(make_run(visibility: "pool", source: %(puts "visible source")))

    get segment_path(segment)
    assert_includes response.body, "visible source"
  end

  test "private run page shows the claimed task's spreadsheet link directly" do
    run = make_run(visibility: "private")
    segment = make_segment(run, status: "claimed", claimant_id: run.owner_id, claimed_at: Time.current)

    get run_path(run)
    assert_includes response.body, segment.edit_url
    assert_includes response.body, "Open the spreadsheet"
    assert_select "form[action=?]", complete_segment_path(segment)
  end
end
