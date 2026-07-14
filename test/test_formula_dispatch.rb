require_relative "formula_eval/harness"

# Subsystem: SEND-ritual method dispatch (the irep lookup pasted into
# CallStack's irep column).
#
# The lookup's primitive fallback infers the receiver's class from its
# register cell. Registers are type-unpredictable: typing in desktop Excel
# yields a native number, but web Excel's values-paste (and the faithful
# --auto executor) keeps numeric text as text. The classifier must resolve
# the same class either way — a bare ISNUMBER() classified text "3" as a
# String receiver, the lookup chain fell through to the not-found fallback,
# and that fallback string was pasted into CallStack as the irep (wedging
# the VM).
class TestFormulaDispatch < FormulaEvalTest
  TIMES_SRC = "3.times { puts :eh }\n".freeze

  TIMES_LOCATE = { irep: { sheet: "irep_main",
                           contains: "(method :times not found",
                           nth: 0 } }.freeze

  def test_sendb_times_resolves_irep_when_receiver_is_text_typed
    r = evaluate(
      source: TIMES_SRC,
      writes: { "Editable_R1" => "3" },
      locate: TIMES_LOCATE,
      values: [:irep],
    )
    assert_equal "times", r[:values]["irep"],
      "dispatch must classify text-typed \"3\" as Integer (a values-paste keeps numeric text as text)"
  end

  def test_sendb_times_resolves_irep_when_receiver_is_a_native_number
    r = evaluate(
      source: TIMES_SRC,
      writes: { "Editable_R1" => 3 },
      locate: TIMES_LOCATE,
      values: [:irep],
    )
    assert_equal "times", r[:values]["irep"],
      "dispatch must classify the native number 3 as Integer"
  end
end
