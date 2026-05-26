require_relative "formula_eval/harness"

# Subsystem: Range allocation + Array slicing via `arr[range]`.
#
# RANGE_INC / RANGE_EXC allocate a Range obj on ObjectHeap with begin /
# end / exclusive rows. The (default-non-optimized) SEND :[] following
# them — or the GETIDX optimized form — recognizes the prior RANGE_*
# and emits a slice flow: a new `sliced_<frame>_<step>` Array obj with a
# length row and up to RangeSlice::SLICE_CAP element rows, each gated by
# `K < length` so trailing rows blank out (COUNTA-clean).
#
# These cases pre-seed the receiver Array + the Range obj on the heap,
# then assert the slice flow's `length` value cell and its index-0 value
# cell. The locators target substrings unique to the slice's per-cell
# formulas.
class TestFormulaRanges < FormulaEvalTest

  # Pre-seed an `obj_arr` 4-element Array + an `obj_rng` Range obj on the
  # heap, with the receiver register (R3) holding `obj_arr` and the range
  # register (R4) holding `obj_rng`. Caller provides begin/end/exclusive.
  def slice_writes(begin_val:, end_val:, exclusive:)
    {
      # Receiver register R3 (irep_main: R3 lives at D10)
      "irep_main!D10" => "obj_arr",
      # Range register R4 (irep_main: R4 lives at D11)
      "irep_main!D11" => "obj_rng",
      # 4-element Array
      "ObjectHeap!A7"  => "obj_arr", "ObjectHeap!B7"  => "length", "ObjectHeap!C7"  => 4,  "ObjectHeap!D7"  => "Array",
      "ObjectHeap!A8"  => "obj_arr", "ObjectHeap!B8"  => 0,        "ObjectHeap!C8"  => 10, "ObjectHeap!D8"  => "Array",
      "ObjectHeap!A9"  => "obj_arr", "ObjectHeap!B9"  => 1,        "ObjectHeap!C9"  => 20, "ObjectHeap!D9"  => "Array",
      "ObjectHeap!A10" => "obj_arr", "ObjectHeap!B10" => 2,        "ObjectHeap!C10" => 30, "ObjectHeap!D10" => "Array",
      "ObjectHeap!A11" => "obj_arr", "ObjectHeap!B11" => 3,        "ObjectHeap!C11" => 40, "ObjectHeap!D11" => "Array",
      # Range obj
      "ObjectHeap!A12" => "obj_rng", "ObjectHeap!B12" => "begin",     "ObjectHeap!C12" => begin_val, "ObjectHeap!D12" => "Range",
      "ObjectHeap!A13" => "obj_rng", "ObjectHeap!B13" => "end",       "ObjectHeap!C13" => end_val,   "ObjectHeap!D13" => "Range",
      "ObjectHeap!A14" => "obj_rng", "ObjectHeap!B14" => "exclusive", "ObjectHeap!C14" => exclusive, "ObjectHeap!D14" => "Range",
    }
  end

  ENDLESS_SLICE_SRC = <<~RUBY.freeze
    arr = [10, 20, 30, 40]
    sliced = arr[1..]
    puts sliced.length
  RUBY

  CLOSED_SLICE_SRC = <<~RUBY.freeze
    arr = [10, 20, 30, 40]
    sliced = arr[1..3]
    puts sliced.length
  RUBY

  NEG_SLICE_SRC = <<~RUBY.freeze
    arr = [10, 20, 30, 40]
    sliced = arr[1..-1]
    puts sliced.length
  RUBY

  # The slice's `length` value cell is the unique cell whose formula
  # contains both `MAX(0,IF` (the length-clamp guard) and the
  # `Editable_R4 & "|end"` (the Range end lookup).
  LEN_CONTAINS = 'MAX(0,IF(INDEX(ObjectHeap_value, MATCH(Editable_R4 & "|end"'.freeze

  def test_endless_slice_length_is_3
    assert_value 3,
      source: ENDLESS_SLICE_SRC,
      writes: slice_writes(begin_val: 1, end_val: "nil", exclusive: 0),
      locate: { len: { sheet: "irep_main", contains: LEN_CONTAINS, nth: 0 } },
      ref: :len
  end

  def test_closed_inclusive_slice_length_is_3
    assert_value 3,
      source: CLOSED_SLICE_SRC,
      writes: slice_writes(begin_val: 1, end_val: 3, exclusive: 0),
      locate: { len: { sheet: "irep_main", contains: LEN_CONTAINS, nth: 0 } },
      ref: :len
  end

  def test_negative_end_slice_length_is_3
    # arr[1..-1] on a 4-element array: -1 wraps to 3, length = 3-1+1 = 3.
    assert_value 3,
      source: NEG_SLICE_SRC,
      writes: slice_writes(begin_val: 1, end_val: -1, exclusive: 0),
      locate: { len: { sheet: "irep_main", contains: LEN_CONTAINS, nth: 0 } },
      ref: :len
  end

  # Slice start cell — unique substring starts with `IF(INDEX(...|begin`
  # (no MAX(0,IF prefix; that belongs to the len cell).
  START_CONTAINS = 'IF(INDEX(ObjectHeap_value, MATCH(Editable_R4 & "|begin"'.freeze

  def test_start_with_negative_begin_wraps_against_receiver_length
    # arr[-2..3] on a 4-element array: -2 wraps to 4 + (-2) = 2.
    src = <<~RUBY
      arr = [10, 20, 30, 40]
      sliced = arr[-2..3]
      puts sliced.length
    RUBY
    assert_value 2,
      source: src,
      writes: slice_writes(begin_val: -2, end_val: 3, exclusive: 0),
      locate: { start: { sheet: "irep_main", contains: START_CONTAINS, nth: 0 } },
      ref: :start
  end

  def test_exclusive_slice_length_is_2
    # arr[1...3] on a 4-element array, exclusive: length = 3-1 = 2.
    src = <<~RUBY
      arr = [10, 20, 30, 40]
      sliced = arr[1...3]
      puts sliced.length
    RUBY
    assert_value 2,
      source: src,
      writes: slice_writes(begin_val: 1, end_val: 3, exclusive: 1),
      locate: { len: { sheet: "irep_main", contains: LEN_CONTAINS, nth: 0 } },
      ref: :len
  end
end
