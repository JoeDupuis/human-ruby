require "minitest/autorun"
require "stringio"
require "json"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "mturk_platform"

class TestMTurkPlatform < Minitest::Test
  Assignment = Struct.new(:assignment_id, :worker_id, :accept_time, :submit_time, :answer)

  ANSWER_NS = "http://mechanicalturk.amazonaws.com/AWSMechanicalTurkDataSchemas/2005-10-01/QuestionFormAnswers.xsd"

  def self.answer_xml(outcome:, comment:)
    task = [{ "comment" => comment, "outcome" => { "done" => outcome == "done", "stuck" => outcome == "stuck" } }]
    %(<?xml version="1.0"?><QuestionFormAnswers xmlns="#{ANSWER_NS}">) +
      "<Answer><QuestionIdentifier>taskAnswers</QuestionIdentifier><FreeText>#{JSON.generate(task)}</FreeText></Answer>" \
      "</QuestionFormAnswers>"
  end

  class FakeGraph
    attr_reader :log

    def initialize
      @log = []
      @n = 0
      @tag = Hash.new(0)
    end

    def provision_copy(seed_path, folder: nil, name: nil)
      @n += 1
      item = "ITEM#{@n}"
      @log << [:provision_copy, item, seed_path, folder]
      { item_id: item, url: "https://edit/#{@n}", permission_id: "perm#{@n}" }
    end

    def revoke(item, perm)
      @log << [:revoke, item, perm]
      true
    end

    def content_tag(item)
      @tag[item] += 1
      "ctag-#{item}-#{@tag[item]}"
    end

    def download(item, path)
      @log << [:download, item, path]
      path
    end
  end

  class FakeMTurk
    attr_reader :log

    def initialize
      @log = []
      @n = 0
    end

    def create_hit(**_kw)
      @n += 1
      @log << [:create_hit]
      HumanRuby::MTurkClient::CreatedHit.new(hit_id: "HIT#{@n}", hit_type_id: "TYPE#{@n}")
    end

    def worker_preview_url(hit_type_id)
      "https://workersandbox.mturk.com/mturk/preview?groupId=#{hit_type_id}"
    end

    def submitted_assignment(hit)
      @log << [:submitted_assignment, hit]
      TestMTurkPlatform::Assignment.new("A-#{hit}", "W1", Time.at(100), Time.at(200))
    end

    def approve(aid, **_kw)
      @log << [:approve, aid]
      true
    end

    def expire(hit)
      @log << [:expire, hit]
      true
    end

    def delete(hit)
      @log << [:delete, hit]
      true
    end
  end

  class NeverSubmitMTurk < FakeMTurk
    def submitted_assignment(_hit) = nil
  end

  class UndeletableMTurk < FakeMTurk
    def delete(_hit)
      raise "cannot delete an accepted HIT"
    end
  end

  class ConstantTagGraph < FakeGraph
    def content_tag(_item)
      "const"
    end
  end

  class AnswerMTurk < FakeMTurk
    def initialize(outcome:, comment:)
      super()
      @answer = TestMTurkPlatform.answer_xml(outcome: outcome, comment: comment)
    end

    def submitted_assignment(hit)
      @log << [:submitted_assignment, hit]
      TestMTurkPlatform::Assignment.new("A-#{hit}", "W1", Time.at(100), Time.at(200), @answer)
    end
  end

  def build(mturk: nil, **opts)
    @graph = FakeGraph.new
    @mturk = mturk || FakeMTurk.new
    HumanRuby::MTurkPlatform.new(
      "prog.xlsx", graph: @graph, mturk: @mturk,
                   sleeper: ->(_s) {}, err: StringIO.new, **opts
    )
  end

  def test_post_provisions_a_fresh_copy_per_dispatch
    platform = build
    h1 = platform.post(dispatch_id: "D1")
    h2 = platform.post(dispatch_id: "D2")

    copies = @graph.log.select { |e| e.first == :provision_copy }
    assert_equal 2, copies.length, "one disposable copy per dispatch"
    assert_equal copies.map { |e| e[1] }.uniq.length, copies.length, "each dispatch gets its own item_id"
    assert_equal %w[human-ruby human-ruby], copies.map { |e| e[3] }, "copies land in the folder"
    assert_equal 2, @mturk.log.count { |e| e.first == :create_hit }, "one HIT per copy"
    refute_nil h1.dispatch_id
    assert_equal "D1", h1.dispatch_id
    assert_equal "D2", h2.dispatch_id
  end

  def test_post_seeds_the_copy_from_the_given_canonical_sheet
    platform = build
    platform.post(dispatch_id: "D1")
    platform.post(dispatch_id: "D2", seed_path: "seg1-filled.xlsx")

    seeds = @graph.log.select { |e| e.first == :provision_copy }.map { |e| e[2] }
    assert_equal "prog.xlsx", seeds[0], "first segment seeds from the canonical workbook"
    assert_equal "seg1-filled.xlsx", seeds[1], "next segment seeds from the adopted filled copy"
  end

  def test_await_reads_back_from_that_dispatchs_own_copy
    platform = build
    h1 = platform.post(dispatch_id: "D1")
    h2 = platform.post(dispatch_id: "D2")
    r1 = platform.await(h1)
    r2 = platform.await(h2)

    refute_equal r1.sheet_path, r2.sheet_path, "each dispatch reads back from its own copy"
    downloads = @graph.log.select { |e| e.first == :download }.map { |e| e[1] }
    assert_equal %w[ITEM1 ITEM2], downloads, "downloads come from each dispatch's own item"
  end

  def test_await_revokes_link_refreshes_and_returns_dispatch_result
    platform = build
    handle = platform.post(dispatch_id: "D1")
    result = platform.await(handle)

    assert_equal "D1", result.dispatch_id
    assert_equal "W1", result.worker_id
    assert_equal Time.at(100), result.accepted_at
    assert_equal Time.at(200), result.submitted_at
    assert_nil result.outcome
    assert_nil result.comment
    refute_nil result.sheet_path
    assert_equal 1, @graph.log.count { |e| e.first == :revoke }, "the segment's link is revoked on submit"
    assert_equal 1, @graph.log.count { |e|
      e.first == :download
    }, "the worker's sheet is downloaded into the working copy"
  end

  def test_await_parses_outcome_and_comment_from_the_answer_xml
    platform = build(mturk: AnswerMTurk.new(outcome: "stuck", comment: "step 4 looked wrong"))
    result = platform.await(platform.post(dispatch_id: "D1"))
    assert_equal :stuck, result.outcome
    assert_equal "step 4 looked wrong", result.comment
  end

  def test_poll_is_non_blocking_and_returns_nil_until_a_submission
    platform = build(mturk: NeverSubmitMTurk.new)
    handle = platform.post(dispatch_id: "D1")
    assert_nil platform.poll(handle), "no submission yet -> poll returns nil without blocking"
    assert_equal 0, @graph.log.count { |e| e.first == :revoke }, "poll must not revoke when there is nothing to harvest"
  end

  def test_poll_harvests_once_and_caches_the_result
    platform = build(mturk: AnswerMTurk.new(outcome: "done", comment: ""))
    handle = platform.post(dispatch_id: "D1")
    first = platform.poll(handle)
    second = platform.poll(handle)
    assert_equal :done, first.outcome
    assert_nil first.comment
    assert_same first, second, "a harvested dispatch is not re-revoked or re-read on a second poll"
    assert_equal 1, @graph.log.count { |e| e.first == :revoke }, "the link is revoked exactly once"
  end

  def test_settle_approves_the_submitted_assignment
    platform = build
    handle = platform.post(dispatch_id: "D1")
    platform.await(handle)
    platform.settle(handle)
    assert_equal([[:approve, "A-HIT1"]], @mturk.log.select { |e| e.first == :approve })
  end

  def test_await_times_out_when_nobody_submits
    platform = build(mturk: NeverSubmitMTurk.new, lifetime: 5, poll_interval: 1)
    handle = platform.post(dispatch_id: "D1")
    err = assert_raises(RuntimeError) { platform.await(handle) }
    assert_match(/expired/, err.message)
  end

  def test_teardown_revokes_expires_and_deletes_an_unaccepted_hit
    platform = build
    platform.post(dispatch_id: "D1")
    platform.teardown
    assert_equal 1, @graph.log.count { |e| e.first == :revoke }, "the still-open link is revoked"
    assert_equal 1, @mturk.log.count { |e| e.first == :expire }, "the still-open HIT is expired"
    assert_equal 1, @mturk.log.count { |e| e.first == :delete }, "the unaccepted HIT is removed, not just expired"
  end

  def test_teardown_still_expires_when_an_accepted_hit_cannot_be_deleted
    platform = build(mturk: UndeletableMTurk.new)
    platform.post(dispatch_id: "D1")
    platform.teardown
    assert_equal 1, @mturk.log.count { |e| e.first == :expire }, "a started HIT is still expired (we pay it; we don't delete it)"
  end

  def test_stuck_submission_skips_the_wait_for_change_stall
    sleeps = 0
    graph = ConstantTagGraph.new
    platform = HumanRuby::MTurkPlatform.new(
      "prog.xlsx", graph: graph, mturk: AnswerMTurk.new(outcome: "stuck", comment: "lost"),
                   sleeper: ->(_s) { sleeps += 1 }, err: StringIO.new,
                   change_timeout: 100, poll_interval: 5
    )
    result = platform.poll(platform.post(dispatch_id: "D1"))
    assert_equal :stuck, result.outcome
    assert_equal 0, sleeps, "a stuck submission is grabbed once for the archive with no wait-for-change stall"
  end

  def test_completed_submission_waits_for_the_sheet_to_sync
    sleeps = 0
    graph = ConstantTagGraph.new
    platform = HumanRuby::MTurkPlatform.new(
      "prog.xlsx", graph: graph, mturk: AnswerMTurk.new(outcome: "done", comment: ""),
                   sleeper: ->(_s) { sleeps += 1 }, err: StringIO.new,
                   change_timeout: 20, poll_interval: 5
    )
    platform.poll(platform.post(dispatch_id: "D1"))
    assert_operator sleeps, :>, 0, "a completed sheet still waits for the worker's edits to propagate"
  end

  def test_teardown_after_await_does_not_double_revoke
    platform = build
    handle = platform.post(dispatch_id: "D1")
    platform.await(handle)
    platform.settle(handle)
    platform.teardown
    assert_equal 1, @graph.log.count { |e| e.first == :revoke }, "await already revoked; teardown must not revoke again"
    assert_equal 0, @mturk.log.count { |e| e.first == :expire }, "settled HIT is not re-expired"
  end

  def test_seals_mturk_and_graph_identifiers
    platform = build
    result = platform.await(platform.post(dispatch_id: "D1"))
    members = result.members
    refute_includes members, :hit_id
    refute_includes members, :permission_id
    refute_includes members, :item_id
    refute_includes members, :assignment_id
  end

  def test_verbose_logs_the_worker_accept_link
    err = StringIO.new
    graph = FakeGraph.new
    mturk = FakeMTurk.new
    platform = HumanRuby::MTurkPlatform.new(
      "prog.xlsx", graph: graph, mturk: mturk, sleeper: ->(_s) {}, err: err, verbose: true
    )
    platform.post(dispatch_id: "D1")
    assert_match(/posted HIT HIT1/, err.string)
    assert_match(%r{groupId=TYPE1}, err.string, "verbose prints a clickable worker accept link")
  end
end
