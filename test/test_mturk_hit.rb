require "minitest/autorun"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "mturk_hit"

class TestMTurkHit < Minitest::Test
  def content(video_url: "https://vid/intro", demo_url: "https://vid/demo", estimated_minutes: HumanRuby::MTurkHit::ESTIMATED_MINUTES)
    HumanRuby::MTurkHit.content(edit_url: "https://edit/1", title: "T", video_url: video_url,
                                demo_url: demo_url, estimated_minutes: estimated_minutes)
  end

  def test_outcome_is_a_native_mutually_exclusive_radio
    c = content
    assert_includes c, %(<input type="radio" name="outcome" value="done" required>)
    assert_includes c, %(<input type="radio" name="outcome" value="stuck" required>)
    refute_includes c, "crowd-radio", "the broken crowd-radio elements that allowed selecting both are gone"
  end

  def test_no_outcome_is_preselected
    refute_includes content, "checked", "nothing is preselected, so a worker is never stuck with a default they cannot clear"
  end

  def test_an_outcome_must_be_chosen_before_submitting
    c = content
    assert_includes c, %(<input type="radio" name="outcome" value="done" required>)
    assert_includes c, %(<input type="radio" name="outcome" value="stuck" required>)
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
    assert_match(/you will still be paid/i, c)
    assert_match(/that's my bug to fix/i, c)
  end

  def test_outcome_options_are_color_coded
    c = content
    assert_match(/#15803d/, c, "the success option is styled green")
    assert_match(/#b91c1c/, c, "the problem option is styled red")
  end

  def test_links_the_intro_video
    c = content(video_url: "https://vid/intro")
    assert_includes c, %(href="https://vid/intro"), "the chosen intro video is linked"
    assert_match(/Intro video/i, c)
  end

  def test_links_a_separate_full_run_demo_video
    c = content(demo_url: "https://vid/demo")
    assert_includes c, %(href="https://vid/demo"), "the full-run demo clip is linked"
    assert_match(/full run demo/i, c)
    assert_match(/not.{0,15}an instruction video/i, c,
                 "the demo is flagged as not an instruction video")
  end

  def test_estimated_minutes_renders_as_a_substitutable_placeholder_by_default
    assert_includes content, "{{ESTIMATED_MINUTES}} minutes",
                    "an un-wired caller emits the literal token for the generator to fill"
  end

  def test_estimated_minutes_is_injected_when_the_generator_computes_it
    c = content(estimated_minutes: 12)
    assert_includes c, "12 minutes"
    refute_includes c, "{{ESTIMATED_MINUTES}}"
  end

  def test_uses_done_wording_not_the_dropped_stop_signal
    c = content
    refute_match(/\bSTOP\b/, c, "the stale 'tells you to STOP' wording is gone")
    assert_match(/when the sheet says you're done/i, c)
  end
end
