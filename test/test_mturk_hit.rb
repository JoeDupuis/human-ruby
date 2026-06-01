require "minitest/autorun"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "mturk_hit"

class TestMTurkHit < Minitest::Test
  def content
    HumanRuby::MTurkHit.content(edit_url: "https://edit/1", title: "T", instructions: "I")
  end

  def test_outcome_is_a_native_mutually_exclusive_radio
    c = content
    assert_includes c, %(<input type="radio" name="outcome" value="done">)
    assert_includes c, %(<input type="radio" name="outcome" value="stuck">)
    refute_includes c, "crowd-radio", "the broken crowd-radio elements that allowed selecting both are gone"
  end

  def test_no_outcome_is_preselected
    refute_includes content, "checked", "nothing is preselected, so a worker is never stuck with a default they cannot clear"
  end

  def test_includes_the_edit_link_and_an_optional_comment
    c = content
    assert_includes c, %(href="https://edit/1")
    assert_includes c, %(name="comment")
  end

  def test_warns_to_accept_before_opening
    assert_match(/accept the hit/i, content)
  end

  def test_asks_completion_in_plain_language_with_paid_reassurance
    c = content
    assert_match(/were you able to complete the run/i, c)
    assert_match(/yes, successfully/i, c)
    assert_match(/no, i hit a problem/i, c)
    assert_includes c, "YOU WILL STILL BE PAID"
  end

  def test_outcome_options_are_color_coded
    c = content
    assert_match(/#15803d/, c, "the success option is styled green")
    assert_match(/#b91c1c/, c, "the problem option is styled red")
  end
end
