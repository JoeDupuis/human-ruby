require "minitest/autorun"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "aws-sdk-mturk"
require "mturk_client"

class TestMTurkClient < Minitest::Test
  def stub
    Aws::MTurk::Client.new(stub_responses: true, region: "us-east-1")
  end

  def test_create_hit_returns_hit_id_and_type_id
    aws = stub
    aws.stub_responses(:create_hit, hit: { hit_id: "HIT123", hit_type_id: "TYPE9" })
    client = HumanRuby::MTurkClient.new(client: aws)
    hit = client.create_hit(
      question: "<HTMLQuestion/>", title: "t", description: "d",
      reward: "0.05", assignment_duration: 3600, lifetime: 3600
    )
    assert_equal "HIT123", hit.hit_id
    assert_equal "TYPE9", hit.hit_type_id
  end

  def test_worker_preview_url_points_at_the_group
    sandbox = HumanRuby::MTurkClient.new(sandbox: true, client: stub)
    assert_equal "https://workersandbox.mturk.com/mturk/preview?groupId=TYPE9", sandbox.worker_preview_url("TYPE9")
    assert_nil sandbox.worker_preview_url(nil)

    prod = HumanRuby::MTurkClient.new(sandbox: false, client: stub)
    assert_equal "https://worker.mturk.com/mturk/preview?groupId=TYPE9", prod.worker_preview_url("TYPE9")
  end

  def test_submitted_assignment_returns_first_submitted
    aws = stub
    aws.stub_responses(:list_assignments_for_hit, assignments: [
                         { assignment_id: "A1", worker_id: "W1", hit_id: "HIT123", assignment_status: "Submitted" }
                       ])
    client = HumanRuby::MTurkClient.new(client: aws)
    a = client.submitted_assignment("HIT123")
    assert_equal "A1", a.assignment_id
    assert_equal "W1", a.worker_id
  end

  def test_submitted_assignment_nil_when_none
    aws = stub
    aws.stub_responses(:list_assignments_for_hit, assignments: [])
    client = HumanRuby::MTurkClient.new(client: aws)
    assert_nil client.submitted_assignment("HIT123")
  end

  def test_approve_expire_delete_send_correct_ops_and_params
    aws = stub
    seen = {}
    aws.stub_responses(:approve_assignment, lambda { |ctx|
      seen[:approve] = ctx.params
      {}
    })
    aws.stub_responses(:update_expiration_for_hit, lambda { |ctx|
      seen[:expire] = ctx.params
      {}
    })
    aws.stub_responses(:delete_hit, lambda { |ctx|
      seen[:delete] = ctx.params
      {}
    })
    client = HumanRuby::MTurkClient.new(client: aws)
    client.approve("A1", feedback: "nice")
    client.expire("HIT123")
    client.delete("HIT123")
    assert_equal "A1", seen[:approve][:assignment_id]
    assert_equal "nice", seen[:approve][:requester_feedback]
    assert_equal "HIT123", seen[:expire][:hit_id]
    assert_equal "HIT123", seen[:delete][:hit_id]
  end

  def test_reward_coerced_to_string
    aws = stub
    captured = nil
    aws.stub_responses(:create_hit, lambda { |ctx|
      captured = ctx.params
      { hit: { hit_id: "HIT9" } }
    })
    client = HumanRuby::MTurkClient.new(client: aws)
    client.create_hit(
      question: "<x/>", title: "t", description: "d",
      reward: 0.05, assignment_duration: 60, lifetime: 60
    )
    assert_equal "0.05", captured[:reward]
    assert_equal 1, captured[:max_assignments]
  end

  def test_list_hits_paginates_until_the_token_runs_out
    aws = stub
    tokens = []
    aws.stub_responses(:list_hits, lambda { |ctx|
      tokens << ctx.params[:next_token]
      if tokens.length == 1
        { hits: [{ hit_id: "H1", hit_status: "Reviewable", title: "one" }], next_token: "PAGE2" }
      else
        { hits: [{ hit_id: "H2", hit_status: "Reviewable", title: "two" }], next_token: nil }
      end
    })
    client = HumanRuby::MTurkClient.new(client: aws)
    hits = client.list_hits
    assert_equal %w[H1 H2], hits.map(&:hit_id)
    assert_equal [nil, "PAGE2"], tokens, "the second page must be requested with the returned token"
  end

  def test_flush_expires_approves_submitted_and_deletes_every_hit
    aws = stub
    expired = []
    approved = []
    deleted = []
    aws.stub_responses(:list_hits, hits: [
                         { hit_id: "H1", hit_status: "Assignable", title: "one" },
                         { hit_id: "H2", hit_status: "Reviewable", title: "two" }
                       ], next_token: nil)
    aws.stub_responses(:update_expiration_for_hit, lambda { |ctx|
      expired << ctx.params[:hit_id]
      {}
    })
    aws.stub_responses(:list_assignments_for_hit, lambda { |ctx|
      if ctx.params[:hit_id] == "H1"
        { assignments: [{ assignment_id: "A1", hit_id: "H1", assignment_status: "Submitted" }] }
      else
        { assignments: [] }
      end
    })
    aws.stub_responses(:approve_assignment, lambda { |ctx|
      approved << ctx.params[:assignment_id]
      {}
    })
    aws.stub_responses(:delete_hit, lambda { |ctx|
      deleted << ctx.params[:hit_id]
      {}
    })

    out = StringIO.new
    result = HumanRuby::MTurkClient.new(client: aws).flush!(out: out)

    assert_equal %w[H1 H2], expired
    assert_equal %w[A1], approved
    assert_equal %w[H1 H2], deleted
    assert_equal 2, result.found
    assert_equal 2, result.deleted
    assert_empty result.skipped
    assert_includes out.string, "deleted H1"
    assert_includes out.string, "approved assignment A1"
  end

  def test_flush_skips_hits_that_cannot_be_deleted
    aws = stub
    aws.stub_responses(:list_hits, hits: [
                         { hit_id: "H1", hit_status: "Assignable", title: "held" }
                       ], next_token: nil)
    aws.stub_responses(:list_assignments_for_hit, assignments: [])
    aws.stub_responses(:delete_hit, lambda { |ctx|
      raise Aws::MTurk::Errors::ServiceError.new(ctx, "a worker currently holds it")
    })

    out = StringIO.new
    result = HumanRuby::MTurkClient.new(client: aws).flush!(out: out)

    assert_equal 0, result.deleted
    assert_equal 1, result.skipped.length
    assert_equal "H1", result.skipped.first.hit_id
    assert_equal "held", result.skipped.first.title
    assert_includes result.skipped.first.error, "a worker currently holds it"
    assert_includes out.string, "SKIPPED H1"
  end

  def test_flush_tolerates_expire_and_assignment_failures_and_still_deletes
    aws = stub
    aws.stub_responses(:list_hits, hits: [
                         { hit_id: "H1", hit_status: "Reviewable", title: "one" }
                       ], next_token: nil)
    aws.stub_responses(:update_expiration_for_hit, lambda { |ctx|
      raise Aws::MTurk::Errors::ServiceError.new(ctx, "already expired")
    })
    aws.stub_responses(:list_assignments_for_hit, lambda { |ctx|
      raise Aws::MTurk::Errors::ServiceError.new(ctx, "throttled")
    })
    aws.stub_responses(:delete_hit, {})

    out = StringIO.new
    result = HumanRuby::MTurkClient.new(client: aws).flush!(out: out)

    assert_equal 1, result.deleted
    assert_empty result.skipped
    assert_includes out.string, "expire failed for H1"
    assert_includes out.string, "assignment check failed for H1"
  end

  def test_flush_works_silently_without_an_out_io
    aws = stub
    aws.stub_responses(:list_hits, hits: [
                         { hit_id: "H1", hit_status: "Reviewable", title: "one" }
                       ], next_token: nil)
    aws.stub_responses(:list_assignments_for_hit, assignments: [])
    result = HumanRuby::MTurkClient.new(client: aws).flush!
    assert_equal 1, result.deleted
  end

  ANSWER_NS = "http://mechanicalturk.amazonaws.com/AWSMechanicalTurkDataSchemas/2005-10-01/QuestionFormAnswers.xsd"

  def answer_xml(fields)
    answers = fields.map do |id, text|
      "<Answer><QuestionIdentifier>#{id}</QuestionIdentifier><FreeText>#{text}</FreeText></Answer>"
    end.join
    %(<?xml version="1.0" encoding="UTF-8"?><QuestionFormAnswers xmlns="#{ANSWER_NS}">#{answers}</QuestionFormAnswers>)
  end

  def test_parse_answer_reads_done_outcome_and_comment
    a = HumanRuby::MTurkClient.parse_answer(answer_xml("outcome" => "done", "comment" => "all good"))
    assert_equal :done, a.outcome
    assert_equal "all good", a.comment
  end

  def test_parse_answer_reads_stuck_outcome
    a = HumanRuby::MTurkClient.parse_answer(answer_xml("outcome" => "stuck", "comment" => "step 4 was wrong"))
    assert_equal :stuck, a.outcome
    assert_equal "step 4 was wrong", a.comment
  end

  def test_parse_answer_blank_comment_becomes_nil
    a = HumanRuby::MTurkClient.parse_answer(answer_xml("outcome" => "done", "comment" => "   "))
    assert_equal :done, a.outcome
    assert_nil a.comment, "an empty optional comment is normalized to nil"
  end

  def test_parse_answer_unknown_or_missing_outcome_is_nil
    a = HumanRuby::MTurkClient.parse_answer(answer_xml("comment" => "no selector"))
    assert_nil a.outcome
    assert_equal "no selector", a.comment
  end

  def test_parse_answer_handles_nil_and_garbage
    assert_nil HumanRuby::MTurkClient.parse_answer(nil).outcome
    assert_nil HumanRuby::MTurkClient.parse_answer("").comment
    assert_nil HumanRuby::MTurkClient.parse_answer("<not xml").outcome
  end

  def taskanswers_xml(json)
    %(<?xml version="1.0" encoding="ASCII"?><QuestionFormAnswers xmlns="#{ANSWER_NS}">) +
      "<Answer><QuestionIdentifier>taskAnswers</QuestionIdentifier><FreeText>#{json}</FreeText></Answer></QuestionFormAnswers>"
  end

  def test_parse_answer_reads_the_real_crowd_form_taskanswers_json
    xml = taskanswers_xml(%([{"comment":"wtf","outcome":{"done":false,"stuck":true}}]))
    a = HumanRuby::MTurkClient.parse_answer(xml)
    assert_equal :stuck, a.outcome
    assert_equal "wtf", a.comment
  end

  def test_parse_answer_taskanswers_done_with_blank_comment
    xml = taskanswers_xml(%([{"comment":"","outcome":{"done":true,"stuck":false}}]))
    a = HumanRuby::MTurkClient.parse_answer(xml)
    assert_equal :done, a.outcome
    assert_nil a.comment
  end

  def test_parse_answer_taskanswers_both_checked_prefers_stuck
    xml = taskanswers_xml(%([{"comment":"x","outcome":{"done":true,"stuck":true}}]))
    assert_equal :stuck, HumanRuby::MTurkClient.parse_answer(xml).outcome
  end

  def test_parse_answer_taskanswers_neither_checked_is_nil
    xml = taskanswers_xml(%([{"comment":"x","outcome":{"done":false,"stuck":false}}]))
    assert_nil HumanRuby::MTurkClient.parse_answer(xml).outcome
  end
end
