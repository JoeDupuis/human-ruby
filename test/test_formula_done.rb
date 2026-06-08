require_relative "formula_eval/harness"

# Subsystem: the unified Done sheet (build_done_sheet in
# lib/spreadsheet_generator.py).
#
# When a program can pause (stdin / extension / segment) the Done sheet is the
# single STOP hub with exactly two outcomes, both driven by the in-between
# resume predicate AND(Exit_code<>"stdin", NOT(Segment_fires), COUNTA(...)>0):
#
#   * resume   -> title/body blank, only a uniform "→ Next step" button
#                 (the CLI wrote an answer back and there's still work).
#   * terminal -> "You are done!" / "You can exit the spreadsheet.", no button.
#                 Reached for a finished program and a stdin/extension pause
#                 alike — the same plain message now. (The segment-fence path
#                 onto this title is covered in test_formula_segment.rb.)
#
# These cases evaluate the live formulas under LibreOffice recalc, locating the
# title and button cells by the literal text each carries.
class TestFormulaDone < FormulaEvalTest
  SRC = "puts gets\n".freeze

  DONE_TITLE = "You are done!".freeze
  CONTINUE   = "→ Next step".freeze

  LOCATE = {
    title:  { sheet: "Done", contains: "You are done!", nth: 0 },
    button: { sheet: "Done", contains: "Next step", nth: 0 },
  }.freeze

  # Default state: the main frame is still seeded (CallStack non-empty) and
  # Exit_code is blank -> the in-between resume state. Title blank, only the
  # Continue button shows.
  def test_resume_state_shows_only_continue_button
    r = evaluate(source: SRC, writes: {}, locate: LOCATE, values: %i[title button])
    assert_equal "", r[:values]["title"].to_s,
      "with work left and no pause the title must be blank"
    assert_equal CONTINUE, r[:values]["button"],
      "the resume state must show the Continue button"
  end

  # CallStack emptied (program finished) -> the unified terminal message, no
  # button. Clearing the seeded main-frame irep cell drops COUNTA to 0.
  def test_done_state_shows_terminal_message
    r = evaluate(source: SRC, writes: { "CallStack!C8" => nil },
                 locate: LOCATE, values: %i[title button])
    assert_equal DONE_TITLE, r[:values]["title"],
      "an empty CallStack must resolve the title to the terminal message"
    assert_equal "", r[:values]["button"].to_s,
      "the terminal state must not show the Continue button"
  end

  # Paused on stdin with work still on the stack -> terminal message (the worker
  # saves & leaves; no Continue button until the CLI writes the value back).
  def test_stdin_pause_shows_terminal_message
    r = evaluate(source: SRC, writes: { "Exit_code" => "stdin" },
                 locate: LOCATE, values: %i[title button])
    assert_equal DONE_TITLE, r[:values]["title"],
      "a stdin pause must resolve the title to the terminal message"
    assert_equal "", r[:values]["button"].to_s,
      "a stdin pause must not show the Continue button"
  end
end
