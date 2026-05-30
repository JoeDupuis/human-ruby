require "minitest/autorun"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "aws-sdk-mturk"
require "mturk_client"

class TestMTurkClient < Minitest::Test
  def stub
    Aws::MTurk::Client.new(stub_responses: true, region: "us-east-1")
  end

  def test_create_hit_returns_hit_id
    aws = stub
    aws.stub_responses(:create_hit, hit: { hit_id: "HIT123" })
    client = HumanRuby::MTurkClient.new(client: aws)
    id = client.create_hit(
      question: "<HTMLQuestion/>", title: "t", description: "d",
      reward: "0.05", assignment_duration: 3600, lifetime: 3600,
    )
    assert_equal "HIT123", id
  end

  def test_submitted_assignment_returns_first_submitted
    aws = stub
    aws.stub_responses(:list_assignments_for_hit, assignments: [
      { assignment_id: "A1", worker_id: "W1", hit_id: "HIT123", assignment_status: "Submitted" },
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
    aws.stub_responses(:approve_assignment, ->(ctx) { seen[:approve] = ctx.params; {} })
    aws.stub_responses(:update_expiration_for_hit, ->(ctx) { seen[:expire] = ctx.params; {} })
    aws.stub_responses(:delete_hit, ->(ctx) { seen[:delete] = ctx.params; {} })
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
      reward: 0.05, assignment_duration: 60, lifetime: 60,
    )
    assert_equal "0.05", captured[:reward]
    assert_equal 1, captured[:max_assignments]
  end
end
