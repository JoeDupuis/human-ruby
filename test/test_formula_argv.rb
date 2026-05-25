require_relative "formula_eval/harness"

# Subsystem: ARGV — `--inputs` values are seeded onto ObjectHeap as an
# Array (obj_argv) plus a "Constant|name|ARGV" lookup row. GETCONST falls
# through its third IFERROR branch to resolve ARGV -> obj_argv, and the
# normal SEND `[]` heap lookup reads the seeded element rows.
class TestFormulaArgv < FormulaEvalTest
  ARGV_SRC = "x = ARGV[0]\ny = ARGV[1]\nputs x\nputs y\n".freeze

  def test_getconst_argv_resolves_to_obj_argv
    r = evaluate(
      source: ARGV_SRC,
      compile_flags: ["--inputs", "hello,world"],
      locate: { argv: { sheet: "irep_main",
                        contains: 'MATCH("Class|name|ARGV"',
                        nth: 0 } },
      values: [:argv],
    )
    assert_equal "obj_argv", r[:values]["argv"],
      "GETCONST(ARGV) must resolve through the Constant|name|ARGV seeded row"
  end

  def test_send_aref_reads_first_argv_element
    # After GETCONST puts "obj_argv" in the SEND-receiver register, the
    # normal SEND :[] primitive (render_aref) looks up
    # obj_argv|<index> in ObjectHeap_lookup_key and returns the seeded value.
    r = evaluate(
      source: ARGV_SRC,
      compile_flags: ["--inputs", "hello,world"],
      writes: {
        "Editable_R3" => "obj_argv",
        "Editable_R4" => 0,
      },
      locate: { aref: { sheet: "irep_main",
                        contains: 'INDEX(ObjectHeap_value, MATCH(Editable_R3 & "|" & Editable_R4',
                        nth: 0 } },
      values: [:aref],
    )
    assert_equal "hello", r[:values]["aref"]
  end

  def test_send_aref_reads_second_argv_element
    r = evaluate(
      source: ARGV_SRC,
      compile_flags: ["--inputs", "hello,world"],
      writes: {
        "Editable_R3" => "obj_argv",
        "Editable_R4" => 1,
      },
      locate: { aref: { sheet: "irep_main",
                        contains: 'INDEX(ObjectHeap_value, MATCH(Editable_R3 & "|" & Editable_R4',
                        nth: 0 } },
      values: [:aref],
    )
    assert_equal "world", r[:values]["aref"]
  end

  # Regression: the seed row order matters because the SEND class-chain
  # lookup picks the class column from the FIRST row matching the
  # receiver's obj_id. If the Constant|name|ARGV row is placed first,
  # SEND :each on ARGV fails with "(method :each not found on obj_argv
  # or its class)". The Array-classed rows must come first.
  EACH_SRC = "ARGV.each { |x| puts x }\n".freeze

  def test_send_each_class_chain_resolves_array_method
    # Walk: receiver=R3="obj_argv". SEND :each ritual builds
    # IFERROR(<direct>, INDEX(ObjectHeap_value,
    #          MATCH(INDEX(ObjectHeap_obj_id,
    #             MATCH("Class|name|" & INDEX(ObjectHeap_class,
    #               MATCH(Editable_R3, ObjectHeap_obj_id, 0)),
    #             ObjectHeap_class_key_value, 0))
    #          & "|:each", ObjectHeap_lookup_key, 0)))
    # When seeded correctly that whole chain resolves to "each"; with the
    # Constant row first it bubbles out of IFERROR to the not-found string.
    r = evaluate(
      source: EACH_SRC,
      compile_flags: ["--inputs", "a,b"],
      writes: { "Editable_R1" => "obj_argv" },
      locate: { send_each: { sheet: "irep_main",
                              contains: '& "|:each"',
                              nth: 0 } },
      values: [:send_each],
    )
    assert_equal "each", r[:values]["send_each"],
      "SEND :each on obj_argv must resolve through obj_Array's :each row"
  end
end
