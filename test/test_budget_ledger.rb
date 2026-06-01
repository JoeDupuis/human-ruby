require "minitest/autorun"
require "stringio"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "budget_ledger"

class TestBudgetLedger < Minitest::Test
  def ledger(**opts)
    HumanRuby::BudgetLedger.new(out: StringIO.new, **opts)
  end

  def test_unbounded_never_asks
    asked = 0
    l = ledger(prompt: lambda {
      asked += 1
      "abort"
    })
    20.times do
      assert l.authorize
      l.charge
    end
    assert_equal 0, asked, "no ceiling -> never prompts"
    assert_equal 20, l.hits
  end

  def test_hit_ceiling_allows_up_to_the_cap_without_prompting
    asked = 0
    l = ledger(max_hits: 3, prompt: lambda {
      asked += 1
      "abort"
    })
    3.times do
      assert l.authorize, "posts up to the ceiling are allowed silently"
      l.charge
    end
    assert_equal 0, asked, "spending up to the ceiling must not prompt"
    assert_equal 3, l.hits
  end

  def test_at_ceiling_pauses_and_asks_then_continues
    answers = ["continue"]
    l = ledger(max_hits: 1, prompt: -> { answers.shift })
    assert l.authorize
    l.charge
    assert l.authorize, "the post that would exceed the ceiling asks, operator says continue"
    l.charge
    assert_equal 2, l.hits, "operator approval lets the run spend past the ceiling"
    assert_empty answers, "the operator was actually consulted"
  end

  def test_at_ceiling_abort_raises_and_does_not_spend
    l = ledger(max_hits: 1, prompt: -> { "abort" })
    l.charge
    err = assert_raises(HumanRuby::BudgetLedger::Aborted) { l.authorize }
    assert_match(/aborted/, err.message)
    assert_equal 1, l.hits, "an aborted authorize must not charge the run"
  end

  def test_ceiling_with_no_prompt_aborts_rather_than_silently_spending
    l = ledger(max_hits: 0)
    assert_raises(HumanRuby::BudgetLedger::Aborted) { l.authorize }
  end

  def test_affordable_predicts_without_spending_or_prompting
    asked = 0
    l = ledger(max_hits: 1, prompt: lambda {
      asked += 1
      "continue"
    })
    assert l.affordable?, "first post is under the ceiling"
    l.charge
    refute l.affordable?, "the next post would cross the ceiling"
    assert_equal 0, asked, "affordable? never prompts"
  end

  def test_spend_ceiling_tracks_dollars
    answers = ["continue"]
    l = ledger(max_spend: 0.10, prompt: -> { answers.shift })
    assert l.authorize(cost: 0.05)
    l.charge(cost: 0.05)
    assert l.authorize(cost: 0.05)
    l.charge(cost: 0.05)
    assert l.authorize(cost: 0.05), "this post crosses the $0.10 ceiling -> asks"
    l.charge(cost: 0.05)
    assert_in_delta 0.15, l.spent, 0.0001
    assert_empty answers
  end
end
