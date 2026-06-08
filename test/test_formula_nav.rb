require_relative "formula_eval/harness"

# Subsystem: Navigation formulas (back-link, _prep CF rules, Nav_prep_ready).
#
# The back_to_active_frame_link formula appears on every irep sheet and on
# VMStack / CallStack. It gates on COUNTA(CallStack_irep): empty stack -> Done
# link; populated stack -> back-to-active-frame link. The _prep sheet has two
# CF rules that tint rows :skip (E2DAF0) when the condition is already met
# (idempotent-skip pattern): notes-empty rule on A4 and ready-set rule on A5.
class TestFormulaNav < FormulaEvalTest
  SRC = <<~RUBY.freeze
    def factorial(n)
      if n <= 1
        1
      else
        n * factorial(n - 1)
      end
    end
    puts factorial(5)
  RUBY

  # The back-link cell on every irep sheet always resolves to the uniform
  # "→ Next step" text — the label no longer changes per state (done/paused/
  # segment), only the hyperlink target does. We locate it by the COUNTA gate
  # expression which is unique to this formula.
  def test_back_link_empty_callstack_shows_next_step
    # Generation pre-seeds the `main` frame at CallStack row 6, so the stack
    # is NOT empty by default. Simulate the user having deleted every frame
    # by clearing the seeded irep cell (COUNTA(CallStack_irep) -> 0).
    r = evaluate(
      source: SRC,
      writes: { "CallStack!C8" => nil },
      locate: {
        back_link: {
          sheet: "irep_factorial",
          contains: "COUNTA(CallStack_irep)=0",
          nth: 0,
        },
      },
      values: [:back_link],
    )
    assert_equal "→ Next step", r[:values]["back_link"],
      "the done state must resolve the back-link to the uniform 'Next step' text"
  end

  def test_back_link_with_frame_shows_active_frame_text
    # A fully-built main frame: irep, base, return_into all set so the
    # active-frame index is unambiguous.
    frame = {
      "CallStack!B8" => 1,
      "CallStack!C8" => "main",
      "CallStack!D8" => 0,
      "CallStack!F8" => 0,
      "CallStack!G8" => "✓",
    }
    r = evaluate(
      source: SRC,
      writes: frame,
      locate: {
        back_link: {
          sheet: "irep_factorial",
          contains: "COUNTA(CallStack_irep)=0",
          nth: 0,
        },
      },
      values: [:back_link],
    )
    assert_equal "→ Next step", r[:values]["back_link"],
      "with a CallStack frame present the back-link must show the next-step text"
  end

  # _prep row 4 (notes-empty rule): when the active irep's notes range is
  # entirely empty the CF rule fires and the row tints :skip (#E2DAF0).
  # We write a single fully-built main frame (return_into set so active-frame
  # idx resolves to it) and leave irep_main's notes column untouched. The
  # notes_empty formula should evaluate TRUE -> CF fires -> :skip.
  # _prep row 4 (notes-empty rule): when the active irep's notes range is
  # entirely empty the CF rule fires and the row tints :skip (#E2DAF0).
  # We write a single fully-built main frame (return_into set so active-frame
  # idx resolves to it) and leave irep_main's notes column untouched. The
  # notes_empty formula should evaluate TRUE -> CF fires -> :skip.
  #
  # Locate substring: the row 4 formula contains the literal string
  # "1. The sheet you are entering has no notes" as its true-branch text.
  def test_prep_notes_empty_rule_tints_skip_when_notes_blank
    frame = {
      "CallStack!B8" => 1,
      "CallStack!C8" => "main",
      "CallStack!D8" => 0,
      "CallStack!F8" => 1,
      "CallStack!G8" => "✓",
    }
    r = evaluate(
      source: SRC,
      writes: frame,
      locate: {
        step1: { sheet: "_prep", contains: "1. The sheet you are entering has no notes", nth: 0 },
      },
      colors: [:step1],
    )
    assert_equal :skip, r[:colors]["step1"]["name"],
      "_prep row 4 must tint :skip when the active irep has no notes"
  end

  # _prep row 5 (ready-set rule): when the active frame's ready cell is
  # non-empty (already marked ready) the CF fires and the row tints :skip.
  #
  # Locate substring: the row 5 formula contains the literal string
  # "2. This frame is already marked ready" as its true-branch text.
  def test_prep_ready_set_rule_tints_skip_when_frame_ready
    frame = {
      "CallStack!B8" => 1,
      "CallStack!C8" => "factorial",
      "CallStack!D8" => 0,
      "CallStack!F8" => 1,
      "CallStack!G8" => "✓",
    }
    r = evaluate(
      source: SRC,
      writes: frame,
      locate: {
        step2: { sheet: "_prep", contains: "3. This frame is already marked ready", nth: 0 },
      },
      colors: [:step2],
    )
    assert_equal :skip, r[:colors]["step2"]["name"],
      "_prep row 5 must tint :skip when the active frame's ready cell is set"
  end

  # Nav_prep_ready: this defined name uses INDIRECT to point at CallStack!G<n>
  # where <n> is the active frame's row. The name has no static destination
  # openpyxl can resolve pre-recalc. We verify indirectly: the _prep row 5
  # link cell shows "" (empty) when ready is already set (the link only shows
  # when ready is NOT set). Locate by "Nav_prep_ready" which appears in the
  # link cell's formula text.
  def test_prep_ready_link_hidden_when_frame_ready
    frame = {
      "CallStack!B8" => 1,
      "CallStack!C8" => "factorial",
      "CallStack!D8" => 0,
      "CallStack!F8" => 1,
      "CallStack!G8" => "✓",
    }
    r = evaluate(
      source: SRC,
      writes: frame,
      locate: {
        link_cell: { sheet: "_prep", contains: "Nav_prep_ready", nth: 0 },
      },
      values: [:link_cell],
    )
    v = r[:values]["link_cell"]
    assert v.nil? || v == "",
      "_prep row 5 link cell must be nil/empty when the frame is already ready (got #{v.inspect})"
  end
end
