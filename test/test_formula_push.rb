require_relative "formula_eval/harness"

# Subsystem: Array#<< heap mutation.
#
# `arr << x` on a heap Array appends one element row (key = current
# length) and bumps the length cell. Two heap operations linked by the
# pre-bump length read; this test pre-seeds the receiver, runs the
# program through recalc, and asserts that the new-length value cell
# and the new-element value cell both resolve to the expected values.
class TestFormulaPush < FormulaEvalTest

  PUSH_SRC = <<~RUBY.freeze
    arr = []
    arr << 10
    arr << 20
    puts arr.length
  RUBY

  # Seed a 2-element receiver on the heap with an EXTRA element row at
  # key=2 — simulating the post-step-1 state of `<<` where the new
  # element row has been added but the length cell hasn't been bumped
  # yet. The bump-step idem condition is "length == element_count";
  # here length=2 but element_count=3, so the bump step fires (its
  # value cell evaluates to 3 = the new length).
  def push_writes(extra = {})
    {
      "irep_main!D9" => "obj_arr",  # Editable_R2 = D9
      "ObjectHeap!A7"  => "obj_arr", "ObjectHeap!B7"  => "length", "ObjectHeap!C7"  => 2, "ObjectHeap!D7"  => "Array",
      "ObjectHeap!A8"  => "obj_arr", "ObjectHeap!B8"  => 0,        "ObjectHeap!C8"  => 100, "ObjectHeap!D8"  => "Array",
      "ObjectHeap!A9"  => "obj_arr", "ObjectHeap!B9"  => 1,        "ObjectHeap!C9"  => 200, "ObjectHeap!D9"  => "Array",
      "ObjectHeap!A10" => "obj_arr", "ObjectHeap!B10" => 2,        "ObjectHeap!C10" => 300, "ObjectHeap!D10" => "Array",
    }.merge(extra)
  end

  # The bump value cell is the stable target = element count (COUNTIF
  # of obj_id rows minus the length row itself). After a correct push
  # but before the bump, target = old_length + 1.
  BUMP_VALUE_CONTAINS = 'COUNTIF(ObjectHeap_obj_id, Editable_R2)'.freeze

  def test_push_target_length_equals_element_count_minus_one
    assert_value 3,
      source: PUSH_SRC,
      writes: push_writes,
      locate: { target_len: { sheet: "irep_main", contains: BUMP_VALUE_CONTAINS, nth: 0 } },
      ref: :target_len
  end

  def test_push_new_element_key_is_current_length
    # The 1b sub-step's column B (key) cell evaluates to the receiver's
    # current length — 2 for a 2-element receiver (the seed has the
    # extra k=2 row stashed, but length cell still reads 2). Use nth=1
    # (head row value cell at M is nth=0).
    assert_value 2,
      source: PUSH_SRC,
      writes: push_writes,
      locate: { key: { sheet: "irep_main",
                        contains: 'IFERROR(INDEX(ObjectHeap_value, MATCH(Editable_R2 & "|length"',
                        nth: 1 } },
      ref: :key
  end

  def test_push_new_element_value_follows_arg_register
    # R3 holds the value being pushed. The 1c sub-step's column C cell
    # is =Editable_R3, evaluates to whatever R3 holds.
    assert_value 1,
      source: PUSH_SRC,
      writes: push_writes("irep_main!D10" => 1),  # Editable_R3 = D10
      locate: { val: { sheet: "irep_main", contains: "=Editable_R3", nth: 1 } },
      ref: :val
  end

  def test_push_bump_description_flips_to_skip_when_length_already_matches
    # Synced state: length=2, element rows at keys 0 and 1 — bump is
    # already done. The description cell flips to "already holds X —
    # continue ↓" via the framework's idem-skip wrapping; the row's
    # CF rule paints it purple.
    synced = {
      "irep_main!D9" => "obj_arr",
      "ObjectHeap!A7" => "obj_arr", "ObjectHeap!B7" => "length", "ObjectHeap!C7" => 2, "ObjectHeap!D7" => "Array",
      "ObjectHeap!A8" => "obj_arr", "ObjectHeap!B8" => 0,        "ObjectHeap!C8" => 100, "ObjectHeap!D8" => "Array",
      "ObjectHeap!A9" => "obj_arr", "ObjectHeap!B9" => 1,        "ObjectHeap!C9" => 200, "ObjectHeap!D9" => "Array",
    }
    r = evaluate(
      source: PUSH_SRC,
      writes: synced,
      locate: { bump_desc: { sheet: "irep_main",
                              contains: "Set the length cell on ObjectHeap",
                              nth: 0 } },
      values: [:bump_desc],
    )
    got = r[:values]["bump_desc"].to_s
    assert_includes got, "already holds",
      "bump description must flip to `already holds X — continue ↓` when length equals element count, got #{got.inspect}"
  end

  def test_push_bump_link_is_blank_when_length_already_matches
    synced = {
      "irep_main!D9" => "obj_arr",
      "ObjectHeap!A7" => "obj_arr", "ObjectHeap!B7" => "length", "ObjectHeap!C7" => 2, "ObjectHeap!D7" => "Array",
      "ObjectHeap!A8" => "obj_arr", "ObjectHeap!B8" => 0,        "ObjectHeap!C8" => 100, "ObjectHeap!D8" => "Array",
      "ObjectHeap!A9" => "obj_arr", "ObjectHeap!B9" => 1,        "ObjectHeap!C9" => 200, "ObjectHeap!D9" => "Array",
    }
    r = evaluate(
      source: PUSH_SRC,
      writes: synced,
      locate: { bump_link: { sheet: "irep_main",
                              contains: '"→ length cell"',
                              nth: 0 } },
      values: [:bump_link],
    )
    got = r[:values]["bump_link"]
    assert got.nil? || got == "",
      "bump link must be blank when length equals element count (no misleading clickable target on a skip), got #{got.inspect}"
  end
end
