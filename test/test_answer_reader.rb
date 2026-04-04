require "minitest/autorun"
require_relative "../lib/answer_reader"

class TestAnswerReader < Minitest::Test
  def test_extracts_output
    worksheet = <<~MD
      # Task Sheet

      ## Your Boxes
      | Box | Label | Value |
      |-----|-------|-------|
      | Box 1 |  | 3 |

      ## Output Sheet
      3

      ## Steps
    MD

    reader = AnswerReader.new(worksheet)
    assert_equal "3", reader.output
  end

  def test_extracts_multiline_output
    worksheet = <<~MD
      ## Output Sheet
      hello
      world
      goodbye

      ## Steps
    MD

    reader = AnswerReader.new(worksheet)
    assert_equal "hello\nworld\ngoodbye", reader.output
  end

  def test_empty_output
    worksheet = <<~MD
      ## Output Sheet
      (Write here when a step tells you to display something)

      ## Steps
    MD

    reader = AnswerReader.new(worksheet)
    assert_equal "", reader.output
  end

  def test_extracts_registers
    worksheet = <<~MD
      ## Your Boxes
      | Box | Label | Value |
      |-----|-------|-------|
      | Box 1 | x | 5 |
      | Box 2 | y | 3 |
      | Box 3 |  |  |

      ## Output Sheet
    MD

    reader = AnswerReader.new(worksheet)
    regs = reader.registers
    assert_equal "5", regs["Box 1"]
    assert_equal "3", regs["Box 2"]
    refute regs.key?("Box 3")
  end

  def test_extracts_inputs
    worksheet = <<~MD
      ## Input Values
      (Pre-filled input values, used in order when an INPUT step appears)
      1. "Alice"
      2. "Bob"

      ## Steps
    MD

    reader = AnswerReader.new(worksheet)
    inputs = reader.inputs_consumed
    assert_equal ['"Alice"', '"Bob"'], inputs
  end

  def test_no_input_section
    worksheet = <<~MD
      ## Output Sheet
      hello

      ## Steps
    MD

    reader = AnswerReader.new(worksheet)
    assert_equal [], reader.inputs_consumed
  end

  def test_read_returns_all_sections
    worksheet = <<~MD
      ## Your Boxes
      | Box | Label | Value |
      |-----|-------|-------|
      | Box 1 |  | 42 |

      ## Output Sheet
      42

      ## Steps
    MD

    result = AnswerReader.new(worksheet).read
    assert_equal "42", result[:output]
    assert_equal({ "Box 1" => "42" }, result[:registers])
    assert_equal [], result[:inputs_consumed]
  end

  def test_output_ignores_placeholder_text
    worksheet = <<~MD
      ## Output Sheet
      (Write here when a step tells you to display something)
      hello

      ## Steps
    MD

    reader = AnswerReader.new(worksheet)
    assert_equal "hello", reader.output
  end

  def test_no_registers_section
    worksheet = <<~MD
      ## Output Sheet
      hello
    MD

    reader = AnswerReader.new(worksheet)
    assert_equal({}, reader.registers)
  end

  def test_output_at_end_of_file
    worksheet = <<~MD
      ## Output Sheet
      final answer
    MD

    reader = AnswerReader.new(worksheet)
    assert_equal "final answer", reader.output
  end
end
