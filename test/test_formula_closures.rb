require_relative "formula_eval/harness"

# Closure machinery: a returned lambda still reads its captured locals
# after the defining frame has popped, because heavy RETURN snapshots
# them into an env on ObjectHeap and GETUPVAR resolves through the
# proc -> closure_frame_id -> env_<fid> chain.
class TestFormulaClosures < FormulaEvalTest
  SRC = <<~RUBY.freeze
    make_counter = -> {
      n = 0
      -> {
        cur = n
        n = n + 1
        cur
      }
    }

    a = make_counter.call
    puts a.call
  RUBY

  # Seed a mid-execution state: make_counter has already run and returned
  # an inner lambda; `a.call` is now executing in frame_id 3 with the
  # inner lambda's proc_id (`proc_2_4`) on the active row. The env_2 row
  # on ObjectHeap holds the captured `n`.
  #
  # ObjectHeap data columns (first_data_row = 5):
  #   A obj_id | B key | C value | D class
  HEAP = {
    "ObjectHeap!A5" => "proc_2_4", "ObjectHeap!B5" => "(role)",           "ObjectHeap!C5" => "lambda",   "ObjectHeap!D5" => "Proc",
    "ObjectHeap!A6" => "proc_2_4", "ObjectHeap!B6" => "irep",             "ObjectHeap!C6" => "lambda_0", "ObjectHeap!D6" => "Proc",
    "ObjectHeap!A7" => "proc_2_4", "ObjectHeap!B7" => "self",             "ObjectHeap!C7" => "main",     "ObjectHeap!D7" => "Proc",
    "ObjectHeap!A8" => "proc_2_4", "ObjectHeap!B8" => "upper",            "ObjectHeap!C8" => "",         "ObjectHeap!D8" => "Proc",
    "ObjectHeap!A9" => "proc_2_4", "ObjectHeap!B9" => "closure_frame_id", "ObjectHeap!C9" => 2,          "ObjectHeap!D9" => "Proc",
    "ObjectHeap!A10" => "env_2",   "ObjectHeap!B10" => "slot_2",          "ObjectHeap!C10" => 7,         "ObjectHeap!D10" => "Env",
  }.freeze

  # CallStack data columns:
  #   B frame_id | C irep | D base | E parked | F proc_id | G return_into |
  #   H ready
  # Only the inner-lambda frame is active.
  STACK = {
    "CallStack!B8" => 1, "CallStack!C8" => "main",         "CallStack!D8" => 0,  "CallStack!H8" => "✓",
    "CallStack!B9" => 3, "CallStack!C9" => "lambda_0__2",   "CallStack!D9" => 8,  "CallStack!H9" => "✓", "CallStack!F9" => "proc_2_4",
  }.freeze

  # Seed: R3 holds a Proc obj_id ("proc_2_4"); ObjectHeap has its |irep
  # row. The SEND :call dispatch formula must resolve to "lambda_0__2"
  # (Proc#call dispatch), NOT to the "(method :call not found)" fallback.
  CALL_SRC = <<~RUBY.freeze
    f = -> { 42 }
    puts f.call
  RUBY

  CALL_HEAP = {
    "ObjectHeap!A5" => "proc_2_4", "ObjectHeap!B5" => "(role)", "ObjectHeap!C5" => "lambda",     "ObjectHeap!D5" => "Proc",
    "ObjectHeap!A6" => "proc_2_4", "ObjectHeap!B6" => "irep",   "ObjectHeap!C6" => "lambda_0__2", "ObjectHeap!D6" => "Proc",
  }.freeze

  def test_send_call_irep_lookup_resolves_to_proc_irep
    skip "set FORMULA_EVAL=1 to run" unless FormulaEval.enabled?

    r = evaluate(
      source: CALL_SRC,
      writes: CALL_HEAP.merge("Editable_R3" => "proc_2_4"),
      locate: {
        irep_lookup: {
          sheet: "irep_main",
          contains: 'Editable_R3 & "|irep"',
        },
      },
      values: [:irep_lookup],
    )
    assert_equal "lambda_0__2", r[:values]["irep_lookup"],
      "SEND :call should resolve irep via the receiver's |irep row when R3 holds a Proc"
  end

  def test_send_call_irep_lookup_fails_when_register_is_zero
    skip "set FORMULA_EVAL=1 to run" unless FormulaEval.enabled?

    r = evaluate(
      source: CALL_SRC,
      writes: { "Editable_R3" => 0 },
      locate: {
        irep_lookup: {
          sheet: "irep_main",
          contains: 'Editable_R3 & "|irep"',
        },
      },
      values: [:irep_lookup],
    )
    assert_match(/method :call not found/, r[:values]["irep_lookup"].to_s,
      "SEND :call with R3=0 (e.g. user skipped MOVE R3 R<src>) should fall through to the error string")
  end

  def test_getupvar_resolves_through_env
    skip "set FORMULA_EVAL=1 to run" unless FormulaEval.enabled?

    r = evaluate(
      source: SRC,
      writes: HEAP.merge(STACK),
      locate: {
        upvar: {
          sheet: "irep_lambda_0__2",
          contains: '=IFERROR(INDEX(ObjectHeap_value, MATCH("env_" & INDEX(ObjectHeap_value, MATCH(INDEX(CallStack_proc_id, MATCH(MAX(CallStack_frame_id), CallStack_frame_id, 0)) & "|closure_frame_id"',
        },
      },
      values: [:upvar],
    )
    assert_equal 7, r[:values]["upvar"],
      "GETUPVAR should read env_2's slot_2 (=7) via inner_proc's closure_frame_id"
  end
end
