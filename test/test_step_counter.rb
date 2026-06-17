require "minitest/autorun"
require "json"
require "stringio"

$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "step_counter"

class TestStepCounter < Minitest::Test
  def test_fixed_counter_returns_the_supplied_count_for_any_seed
    counter = HumanRuby::FixedStepCounter.new(42)
    assert_equal 42, counter.count("anything.xlsx")
    assert_equal 42, counter.count(nil)
  end

  def test_executor_counter_delegates_to_its_runner
    counter = HumanRuby::ExecutorStepCounter.new(out: nil, runner: ->(_seed) { 7 })
    assert_equal 7, counter.count("seg.xlsx")
  end

  def test_executor_counter_refuses_a_nil_seed
    counter = HumanRuby::ExecutorStepCounter.new(out: nil, runner: ->(_seed) { 7 })
    assert_raises(HumanRuby::StepCounter::MeasureError) { counter.count(nil) }
  end

  def test_executor_counter_logs_when_verbose
    log = StringIO.new
    counter = HumanRuby::ExecutorStepCounter.new(out: log, verbose: true, runner: ->(_seed) { 12 })
    counter.count("seg.xlsx")
    assert_includes log.string, "measured 12 steps"
  end

  def test_parse_result_returns_ticks_when_the_program_finished
    counter = HumanRuby::ExecutorStepCounter.new(out: nil)
    json = JSON.generate("stop_reached" => true, "segment_reached" => false, "ticks" => 153)
    assert_equal 153, counter.parse_result(json)
  end

  def test_parse_result_returns_ticks_when_a_segment_fence_was_reached
    counter = HumanRuby::ExecutorStepCounter.new(out: nil)
    json = JSON.generate("stop_reached" => false, "segment_reached" => true, "ticks" => 40)
    assert_equal 40, counter.parse_result(json)
  end

  def test_parse_result_raises_when_neither_stop_nor_segment_reached
    counter = HumanRuby::ExecutorStepCounter.new(out: nil)
    json = JSON.generate("stop_reached" => false, "segment_reached" => false, "ticks" => 100_000)
    err = assert_raises(HumanRuby::StepCounter::MeasureError) { counter.parse_result(json) }
    assert_includes err.message, "--steps"
  end

  def test_parse_result_raises_on_unparseable_output
    counter = HumanRuby::ExecutorStepCounter.new(out: nil)
    assert_raises(HumanRuby::StepCounter::MeasureError) { counter.parse_result("not json") }
  end
end
