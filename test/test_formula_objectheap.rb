require_relative "formula_eval/harness"

# Subsystem: ObjectHeap — dynamic formulas that read/write the object heap.
#
# ObjectHeap layout (first data row = 6):
#   A obj_id | B key | C value | D class (auto-filled via VLOOKUP)
#   E cell_ref (ADDRESS formula) | F link (HYPERLINK if B starts with ":")
#   G lookup_key (=A&"|"&B) | H class_key_value (=D&"|"&B&"|"&C)
#   I obj_id_num (numeric of "obj_N" via --MID)
#
# Named ranges: ObjectHeap_obj_id, _key, _value, _class, _lookup_key,
#   _class_key_value, _obj_id_num.
#
# IMPORTANT: All Editable_R<n> names are SHEET-SCOPED. The _resolve helper in
# recalc.py picks the first sheet that has the name, which is irep_main.
# For formulas in other sheets (irep_C#g, irep_m, etc.) use explicit
# "SheetName!D<row>" addresses to write to the correct register cell.
#   irep_main: Editable_R0=D7, R1=D8, R2=D9, ...
#   irep_<other>: Editable_R0=D7, R1=D8, ... (same column pattern)
class TestFormulaObjectHeap < FormulaEvalTest

  # ---------------------------------------------------------------------------
  # 1. GETIV — reads instance variable from self (R0) on the heap
  # Formula: =IFERROR(INDEX(ObjectHeap_value,
  #            MATCH(Editable_R0 & "|@v", ObjectHeap_lookup_key, 0)), "nil")
  # ---------------------------------------------------------------------------

  GETIV_SRC = <<~RUBY.freeze
    class C
      def initialize
        @v = 0
      end
      def g
        @v
      end
    end
    C.new.g
  RUBY

  def test_getiv_returns_heap_value_when_row_present
    # Write to irep_C#g's Editable_R0 (= irep_C#g!D7), not irep_main's.
    r = evaluate(
      source: GETIV_SRC,
      writes: {
        "irep_C#g!D7"   => "obj_5",
        "ObjectHeap!A7" => "obj_5",
        "ObjectHeap!B7" => "@v",
        "ObjectHeap!C7" => "42",
        "ObjectHeap!D7" => "C",
      },
      locate: { getiv: { sheet: "irep_C#g",
                          contains: 'INDEX(ObjectHeap_value, MATCH(Editable_R0 & "|@v"',
                          nth: 0 } },
      values: [:getiv],
    )
    assert_equal "42", r[:values]["getiv"],
      "GETIV must resolve ObjectHeap lookup_key match and return the value column"
  end

  def test_getiv_returns_nil_when_no_heap_row
    # irep_C#g!D7 = "obj_99" but no heap row for obj_99|@v
    r = evaluate(
      source: GETIV_SRC,
      writes: { "irep_C#g!D7" => "obj_99" },
      locate: { getiv: { sheet: "irep_C#g",
                          contains: 'INDEX(ObjectHeap_value, MATCH(Editable_R0 & "|@v"',
                          nth: 0 } },
      values: [:getiv],
    )
    assert_equal "nil", r[:values]["getiv"],
      "GETIV must fall through IFERROR to 'nil' when no matching row on ObjectHeap"
  end

  # ---------------------------------------------------------------------------
  # 2. CLASS — allocate or reopen a class (canonical circular-ref avoidance)
  # Formula: =IFERROR(INDEX(ObjectHeap_obj_id,
  #            MATCH("Class|name|Bob", ObjectHeap_class_key_value, 0)),
  #            "obj_" & (1 + MAX(ObjectHeap_obj_id_num)))
  # ---------------------------------------------------------------------------

  CLASS_SRC = "class Bob\nend\n".freeze

  def test_class_next_or_existing_returns_next_id_on_empty_heap
    # Only obj_0 (the "main" self) exists on the heap. No Class|name|Bob row.
    # MAX(ObjectHeap_obj_id_num) = 0 (obj_0 -> num 0). Expected: "obj_1".
    r = evaluate(
      source: CLASS_SRC,
      locate: { next_id: { sheet: "irep_main",
                            contains: 'MATCH("Class|name|Bob", ObjectHeap_class_key_value, 0)',
                            nth: 0 } },
      values: [:next_id],
    )
    assert_equal "obj_1", r[:values]["next_id"],
      "CLASS next_or_existing must compute 'obj_1' when heap has only obj_0"
  end

  def test_class_next_or_existing_returns_existing_id_when_class_present
    # Pre-populate heap with Bob already at obj_3. D7 is auto-filled formula
    # but we must write it directly so helper columns (H) recalculate properly.
    r = evaluate(
      source: CLASS_SRC,
      writes: {
        "ObjectHeap!A7" => "obj_3",
        "ObjectHeap!B7" => "name",
        "ObjectHeap!C7" => "Bob",
        "ObjectHeap!D7" => "Class",
      },
      locate: { existing: { sheet: "irep_main",
                             contains: 'MATCH("Class|name|Bob", ObjectHeap_class_key_value, 0)',
                             nth: 0 } },
      values: [:existing],
    )
    assert_equal "obj_3", r[:values]["existing"],
      "CLASS next_or_existing must return the existing obj_id when Bob is already on ObjectHeap"
  end

  def test_class_step2_desc_flips_when_class_present
    # D23 = IFERROR("2. `Bob` is already on ObjectHeap as " & found_obj_id & "...", ...)
    r = evaluate(
      source: CLASS_SRC,
      writes: {
        "ObjectHeap!A7" => "obj_3",
        "ObjectHeap!B7" => "name",
        "ObjectHeap!C7" => "Bob",
        "ObjectHeap!D7" => "Class",
      },
      locate: { step2: { sheet: "irep_main",
                          contains: "`Bob` is already on ObjectHeap as",
                          nth: 0 } },
      values: [:step2],
    )
    assert_equal "2. `Bob` is already on ObjectHeap as obj_3. You're done with this opcode.",
      r[:values]["step2"],
      "CLASS step2 description must show the existing obj_id when Bob is on ObjectHeap"
  end

  def test_class_step2_desc_shows_not_yet_when_class_absent
    r = evaluate(
      source: CLASS_SRC,
      locate: { step2: { sheet: "irep_main",
                          contains: "`Bob` is already on ObjectHeap as",
                          nth: 0 } },
      values: [:step2],
    )
    assert_equal "2. `Bob` is not on ObjectHeap yet — continue with the next sub-step ↓.",
      r[:values]["step2"],
      "CLASS step2 description must show 'not yet' when Bob is absent"
  end

  # ---------------------------------------------------------------------------
  # 3. CLASS superclass register
  # Formula: =IF(OR(ISBLANK(Editable_R2), Editable_R2="nil"), "Object", Editable_R2)
  # (In irep_main: Editable_R2 = irep_main!D9)
  # ---------------------------------------------------------------------------

  def test_class_superclass_blank_register_yields_object
    r = evaluate(
      source: CLASS_SRC,
      locate: { sup: { sheet: "irep_main", contains: 'ISBLANK(Editable_R', nth: 0 } },
      values: [:sup],
    )
    assert_equal "Object", r[:values]["sup"],
      "CLASS superclass formula must yield 'Object' when superclass register is blank"
  end

  def test_class_superclass_register_set_yields_that_value
    # Editable_R2 is in irep_main (CLASS is in irep_main), so write irep_main!D9
    r = evaluate(
      source: CLASS_SRC,
      writes: { "irep_main!D9" => "obj_7" },
      locate: { sup: { sheet: "irep_main", contains: 'ISBLANK(Editable_R', nth: 0 } },
      values: [:sup],
    )
    assert_equal "obj_7", r[:values]["sup"],
      "CLASS superclass formula must yield the register value when it is set"
  end

  # ---------------------------------------------------------------------------
  # 4. GETCONST — constant lookup (class first, then module fallback)
  # Formula: =IFERROR(INDEX(ObjectHeap_obj_id, MATCH("Class|name|Foo", ...)),
  #            IFERROR(INDEX(ObjectHeap_obj_id, MATCH("Module|name|Foo", ...)),
  #                    "(constant `Foo` not found on ObjectHeap)"))
  # In test_getconst.xlsx (class Foo; end; Foo), the GETCONST step is at
  # E35 (nth=2 of the "Class|name|Foo" substring, after the CLASS E22/D23).
  # ---------------------------------------------------------------------------

  GETCONST_SRC = "class Foo\nend\nFoo\n".freeze

  def test_getconst_returns_obj_id_when_class_present
    r = evaluate(
      source: GETCONST_SRC,
      writes: {
        "ObjectHeap!A7" => "obj_2",
        "ObjectHeap!B7" => "name",
        "ObjectHeap!C7" => "Foo",
        "ObjectHeap!D7" => "Class",
      },
      locate: { getconst: { sheet: "irep_main",
                             contains: 'MATCH("Class|name|Foo", ObjectHeap_class_key_value, 0)',
                             nth: 2 } },
      values: [:getconst],
    )
    assert_equal "obj_2", r[:values]["getconst"],
      "GETCONST must return the class obj_id via Class|name|Foo lookup"
  end

  def test_getconst_returns_not_found_when_absent
    r = evaluate(
      source: GETCONST_SRC,
      locate: { getconst: { sheet: "irep_main",
                             contains: 'MATCH("Class|name|Foo", ObjectHeap_class_key_value, 0)',
                             nth: 2 } },
      values: [:getconst],
    )
    assert_equal "(constant `Foo` not found on ObjectHeap)", r[:values]["getconst"],
      "GETCONST must fall through both IFERROR branches and show not-found message"
  end

  # ---------------------------------------------------------------------------
  # 5. KEY_P — test whether a key exists in the kwargs dict
  # Formula: =ISNUMBER(MATCH(Editable_R1 & "|:a", ObjectHeap_lookup_key, 0))
  # NOTE: Editable_R1 in irep_m sheet is at irep_m!D8.
  # ---------------------------------------------------------------------------

  KEYP_SRC = <<~RUBY.freeze
    def m(a: 1, b: 2)
      a + b
    end
    m(a: 10)
  RUBY

  def test_key_p_returns_true_when_key_present_in_kwargs_dict
    # Write irep_m!D8 (= irep_m Editable_R1) and the heap row
    r = evaluate(
      source: KEYP_SRC,
      writes: {
        "irep_m!D8"     => "kwargs_2",
        "ObjectHeap!A7" => "kwargs_2",
        "ObjectHeap!B7" => ":a",
        "ObjectHeap!C7" => "10",
        "ObjectHeap!D7" => "Hash",
      },
      locate: { keyp: { sheet: "irep_m",
                         contains: 'ISNUMBER(MATCH(Editable_R1 & "|:a"',
                         nth: 0 } },
      values: [:keyp],
    )
    assert_equal true, r[:values]["keyp"],
      "KEY_P must return TRUE when the key is present in ObjectHeap"
  end

  def test_key_p_returns_false_when_key_absent_from_kwargs_dict
    r = evaluate(
      source: KEYP_SRC,
      writes: { "irep_m!D8" => "kwargs_2" },
      locate: { keyp: { sheet: "irep_m",
                         contains: 'ISNUMBER(MATCH(Editable_R1 & "|:a"',
                         nth: 0 } },
      values: [:keyp],
    )
    assert_equal false, r[:values]["keyp"],
      "KEY_P must return FALSE when the key is absent from ObjectHeap"
  end

  # ---------------------------------------------------------------------------
  # 6. KARG — read a kwarg value from the dict
  # Formula: =INDEX(ObjectHeap_value, MATCH(Editable_R1 & "|:a", ObjectHeap_lookup_key, 0))
  # ---------------------------------------------------------------------------

  KARG_SRC = <<~RUBY.freeze
    def m(a:)
      a
    end
    m(a: 1)
  RUBY

  def test_karg_returns_value_from_heap_for_key
    # irep_m!D8 is Editable_R1 for irep_m sheet
    r = evaluate(
      source: KARG_SRC,
      writes: {
        "irep_m!D8"     => "kwargs_2",
        "ObjectHeap!A7" => "kwargs_2",
        "ObjectHeap!B7" => ":a",
        "ObjectHeap!C7" => "99",
        "ObjectHeap!D7" => "Hash",
      },
      locate: { karg: { sheet: "irep_m",
                         contains: 'INDEX(ObjectHeap_value, MATCH(Editable_R1 & "|:a"',
                         nth: 0 } },
      values: [:karg],
    )
    assert_equal "99", r[:values]["karg"],
      "KARG must read the value from ObjectHeap via lookup_key MATCH"
  end

  # ---------------------------------------------------------------------------
  # 7. KEYEND — check no leftover kwargs
  # Formula: =IF(COUNTIF(ObjectHeap_obj_id, Editable_R1)>0,
  #              "ArgumentError...", "Continue...")
  # ---------------------------------------------------------------------------

  def test_keyend_returns_continue_when_kwargs_dict_deleted
    # kwargs_2 not on heap -> COUNTIF = 0 -> "Continue"
    r = evaluate(
      source: KARG_SRC,
      writes: { "irep_m!D8" => "kwargs_2" },
      locate: { keyend: { sheet: "irep_m",
                           contains: 'COUNTIF(ObjectHeap_obj_id, Editable_R1)',
                           nth: 0 } },
      values: [:keyend],
    )
    assert_equal "Continue to the next step.", r[:values]["keyend"],
      "KEYEND must show 'Continue' when the kwargs dict obj_id is not on ObjectHeap"
  end

  def test_keyend_returns_argument_error_when_kwargs_dict_still_present
    # Simulate: kwargs_2 row still exists on ObjectHeap
    r = evaluate(
      source: KARG_SRC,
      writes: {
        "irep_m!D8"     => "kwargs_2",
        "ObjectHeap!A7" => "kwargs_2",
        "ObjectHeap!B7" => ":leftover",
        "ObjectHeap!C7" => "oops",
        "ObjectHeap!D7" => "Hash",
      },
      locate: { keyend: { sheet: "irep_m",
                           contains: 'COUNTIF(ObjectHeap_obj_id, Editable_R1)',
                           nth: 0 } },
      values: [:keyend],
    )
    assert_equal "ArgumentError: unknown keyword left in the kwargs dict. Stop.",
      r[:values]["keyend"],
      "KEYEND must raise ArgumentError when kwargs dict still has rows on ObjectHeap"
  end

  # ---------------------------------------------------------------------------
  # 8. SETIV — write an ivar; class_lookup reads class of self from heap
  # Formula: =IFERROR(INDEX(ObjectHeap_class, MATCH(Editable_R0, ObjectHeap_obj_id, 0)), "")
  # ---------------------------------------------------------------------------

  SETIV_SRC = <<~RUBY.freeze
    class C
      def initialize
        @v = 1
      end
    end
    C.new
  RUBY

  def test_setiv_class_lookup_returns_class_of_self
    # irep_C#initialize!D7 is Editable_R0 for that sheet
    r = evaluate(
      source: SETIV_SRC,
      writes: {
        "irep_C#initialize!D7" => "obj_5",
        "ObjectHeap!A7"        => "obj_5",
        "ObjectHeap!B7"        => "(role)",
        "ObjectHeap!C7"        => "some_instance",
        "ObjectHeap!D7"        => "C",
      },
      locate: { class_lookup: { sheet: "irep_C#initialize",
                                  contains: 'IFERROR(INDEX(ObjectHeap_class, MATCH(Editable_R0, ObjectHeap_obj_id, 0))',
                                  nth: 0 } },
      values: [:class_lookup],
    )
    assert_equal "C", r[:values]["class_lookup"],
      "SETIV class_lookup must return the class of self from ObjectHeap"
  end

  def test_setiv_class_lookup_returns_empty_when_self_not_on_heap
    r = evaluate(
      source: SETIV_SRC,
      writes: { "irep_C#initialize!D7" => "obj_99" },
      locate: { class_lookup: { sheet: "irep_C#initialize",
                                  contains: 'IFERROR(INDEX(ObjectHeap_class, MATCH(Editable_R0, ObjectHeap_obj_id, 0))',
                                  nth: 0 } },
      values: [:class_lookup],
    )
    got = r[:values]["class_lookup"]
    assert got.nil? || got == "",
      "SETIV class_lookup must return nil or '' when self is not on ObjectHeap, got #{got.inspect}"
  end

  # ---------------------------------------------------------------------------
  # 9. HASH — obj_id computation
  # Formula: ="hash_" & MAX(CallStack_frame_id) & "_" & <step>
  # ---------------------------------------------------------------------------

  HASH_SRC = "h = {a: 1}\n".freeze

  def test_hash_obj_id_uses_max_callstack_frame_id
    # With CallStack frame_id=3, the hash obj_id must be "hash_3_<step>"
    r = evaluate(
      source: HASH_SRC,
      writes: {
        "CallStack!B6" => 3,
        "CallStack!C6" => "main",
        "CallStack!D6" => 0,
        "CallStack!G6" => "✓",
      },
      locate: { hash_id: { sheet: "irep_main",
                            contains: '"hash_" & MAX(CallStack_frame_id) & "_"',
                            nth: 0 } },
      values: [:hash_id],
    )
    val = r[:values]["hash_id"]
    assert val.to_s.start_with?("hash_3_"),
      "HASH obj_id must start with 'hash_3_' when MAX(CallStack_frame_id)=3, got #{val.inspect}"
  end

  def test_hash_obj_id_with_no_callstack_entry
    # With no CallStack data, MAX(CallStack_frame_id) = 0 or blank -> hash_0_<step>
    r = evaluate(
      source: HASH_SRC,
      locate: { hash_id: { sheet: "irep_main",
                            contains: '"hash_" & MAX(CallStack_frame_id) & "_"',
                            nth: 0 } },
      values: [:hash_id],
    )
    val = r[:values]["hash_id"]
    assert val.to_s.start_with?("hash_"),
      "HASH obj_id must start with 'hash_' even with empty CallStack, got #{val.inspect}"
  end

  # ---------------------------------------------------------------------------
  # 10. ObjectHeap helper columns
  # G (lookup_key)      = IF(A="", "", A & "|" & B)
  # H (class_key_value) = IF(A="", "", D & "|" & B & "|" & C)
  # I (obj_id_num)      = IFERROR(--MID(A, 5, 99), 0)
  # D (class auto-fill) = IFERROR(IF(A="", "", VLOOKUP(A, $A$6:D<prev>, 4, FALSE)), "")
  # ---------------------------------------------------------------------------

  HELPER_SRC = "class Bob\nend\n".freeze

  def test_objectheap_lookup_key_helper_concatenates_id_and_key
    r = evaluate(
      source: HELPER_SRC,
      writes: {
        "ObjectHeap!A7" => "obj_3",
        "ObjectHeap!B7" => "name",
        "ObjectHeap!C7" => "Bob",
        "ObjectHeap!D7" => "Class",
      },
      values: ["ObjectHeap!G7"],
    )
    assert_equal "obj_3|name", r[:values]["ObjectHeap!G7"],
      "ObjectHeap G (lookup_key) must be A & '|' & B"
  end

  def test_objectheap_class_key_value_helper_concatenates_three_cols
    r = evaluate(
      source: HELPER_SRC,
      writes: {
        "ObjectHeap!A7" => "obj_3",
        "ObjectHeap!B7" => "name",
        "ObjectHeap!C7" => "Bob",
        "ObjectHeap!D7" => "Class",
      },
      values: ["ObjectHeap!H7"],
    )
    assert_equal "Class|name|Bob", r[:values]["ObjectHeap!H7"],
      "ObjectHeap H (class_key_value) must be D & '|' & B & '|' & C"
  end

  def test_objectheap_obj_id_num_extracts_numeric_part
    r = evaluate(
      source: HELPER_SRC,
      writes: {
        "ObjectHeap!A7" => "obj_42",
        "ObjectHeap!B7" => "name",
        "ObjectHeap!C7" => "Bob",
        "ObjectHeap!D7" => "Class",
      },
      values: ["ObjectHeap!I7"],
    )
    assert_equal 42, r[:values]["ObjectHeap!I7"],
      "ObjectHeap I (obj_id_num) must extract the numeric part of obj_42 => 42"
  end

  def test_objectheap_d_auto_fill_vlookup_inherits_class_from_same_obj_id
    # D row 8 formula: =IFERROR(IF(A8="", "", VLOOKUP(A8, $A$6:D7, 4, FALSE)), "")
    # With A7="obj_3", D7="Class" (written), A8="obj_3", D8 should auto-fill "Class"
    r = evaluate(
      source: HELPER_SRC,
      writes: {
        "ObjectHeap!A7" => "obj_3",
        "ObjectHeap!B7" => "name",
        "ObjectHeap!C7" => "Bob",
        "ObjectHeap!D7" => "Class",
        "ObjectHeap!A8" => "obj_3",
        "ObjectHeap!B8" => "superclass",
        "ObjectHeap!C8" => "Object",
      },
      values: ["ObjectHeap!D8"],
    )
    assert_equal "Class", r[:values]["ObjectHeap!D8"],
      "ObjectHeap D auto-fill must VLOOKUP class from an earlier row with the same obj_id"
  end

  # ---------------------------------------------------------------------------
  # 11. OCLASS — load ::Object class (same formula shape as CLASS)
  # The OCLASS opcode appears in programs that use `class << ...` (SCLASS) which
  # first loads Object root. We use a program with class << self to emit SCLASS,
  # but the OCLASS formula still appears in the main irep.
  #
  # In test_sclass.xlsx (class C; end; class << C; def f; end; end; C.f), the
  # OCLASS step emits at E27 (MATCH("Class|name|Object"...) nth=0) in irep_main.
  # ---------------------------------------------------------------------------

  SCLASS_SRC = <<~RUBY.freeze
    class C
    end
    class << C
      def f
        42
      end
    end
    C.f
  RUBY

  # OP_OCLASS is emitted by the colon3 (`::Name`) operator: load the root
  # Object, then resolve the constant from it. `x = ::String` produces the
  # single-IFERROR OCLASS allocation formula, and "Class|name|Object" is
  # unique to it (the trailing GETCONST :String keys off "String").
  OCLASS_SRC = "x = ::String\n".freeze

  def test_oclass_returns_next_id_when_object_not_on_heap
    # OCLASS formula looks up "Class|name|Object"; no such row -> IFERROR -> next id
    r = evaluate(
      source: OCLASS_SRC,
      locate: { oclass: { sheet: "irep_main",
                           contains: 'MATCH("Class|name|Object", ObjectHeap_class_key_value, 0)',
                           nth: 0 } },
      values: [:oclass],
    )
    val = r[:values]["oclass"]
    assert val.to_s.start_with?("obj_"),
      "OCLASS next_or_existing must return 'obj_N' when Object is not on heap, got #{val.inspect}"
  end

  def test_oclass_returns_existing_id_when_object_on_heap
    r = evaluate(
      source: OCLASS_SRC,
      writes: {
        "ObjectHeap!A7" => "obj_1",
        "ObjectHeap!B7" => "name",
        "ObjectHeap!C7" => "Object",
        "ObjectHeap!D7" => "Class",
      },
      locate: { oclass: { sheet: "irep_main",
                           contains: 'MATCH("Class|name|Object", ObjectHeap_class_key_value, 0)',
                           nth: 0 } },
      values: [:oclass],
    )
    assert_equal "obj_1", r[:values]["oclass"],
      "OCLASS must return existing obj_id when Object class is already on ObjectHeap"
  end

  # ---------------------------------------------------------------------------
  # 12. SCLASS — find singleton class of an object
  # Formula: =IFERROR(INDEX(ObjectHeap_obj_id,
  #            MATCH("Class|singleton_of|" & Editable_R<a>, ObjectHeap_class_key_value, 0)),
  #            "obj_" & (1 + MAX(ObjectHeap_obj_id_num)))
  # In SCLASS_SRC's irep_main, the SCLASS step is at E41 (singleton_of| nth=0).
  # The register holding the object is at irep_main!D8 (Editable_R1 for main).
  # ---------------------------------------------------------------------------

  def test_sclass_returns_existing_singleton_class
    r = evaluate(
      source: SCLASS_SRC,
      writes: {
        "irep_main!D8"  => "obj_2",
        "ObjectHeap!A7" => "obj_9",
        "ObjectHeap!B7" => "singleton_of",
        "ObjectHeap!C7" => "obj_2",
        "ObjectHeap!D7" => "Class",
      },
      locate: { sclass: { sheet: "irep_main",
                           contains: "singleton_of|",
                           nth: 0 } },
      values: [:sclass],
    )
    assert_equal "obj_9", r[:values]["sclass"],
      "SCLASS must return existing singleton class obj_id via singleton_of match"
  end

  def test_sclass_returns_next_id_when_no_singleton_class
    r = evaluate(
      source: SCLASS_SRC,
      writes: { "irep_main!D8" => "obj_2" },
      locate: { sclass: { sheet: "irep_main",
                           contains: "singleton_of|",
                           nth: 0 } },
      values: [:sclass],
    )
    val = r[:values]["sclass"]
    assert val.to_s.start_with?("obj_"),
      "SCLASS must compute next obj_id when no singleton class exists, got #{val.inspect}"
  end

  # ---------------------------------------------------------------------------
  # 13. MODULE — define/reopen a module (same shape as CLASS but for Module)
  # ---------------------------------------------------------------------------

  MODULE_SRC = "module Moo\nend\n".freeze

  def test_module_next_or_existing_returns_next_id_on_empty_heap
    r = evaluate(
      source: MODULE_SRC,
      locate: { mod_id: { sheet: "irep_main",
                           contains: 'MATCH("Module|name|Moo", ObjectHeap_class_key_value, 0)',
                           nth: 0 } },
      values: [:mod_id],
    )
    assert_equal "obj_1", r[:values]["mod_id"],
      "MODULE next_or_existing must compute 'obj_1' when heap has only obj_0"
  end

  def test_module_next_or_existing_returns_existing_when_present
    r = evaluate(
      source: MODULE_SRC,
      writes: {
        "ObjectHeap!A7" => "obj_4",
        "ObjectHeap!B7" => "name",
        "ObjectHeap!C7" => "Moo",
        "ObjectHeap!D7" => "Module",
      },
      locate: { mod_id: { sheet: "irep_main",
                           contains: 'MATCH("Module|name|Moo", ObjectHeap_class_key_value, 0)',
                           nth: 0 } },
      values: [:mod_id],
    )
    assert_equal "obj_4", r[:values]["mod_id"],
      "MODULE next_or_existing must return existing obj_id when Moo is already on heap"
  end

  ARRAY_SRC = "a = [10, 20, 30]\nputs a\n".freeze
  BLOCK_SRC = "a = [1, 2]\na.each { |x| puts x }\n".freeze
  FRAME_SEED = lambda do |fid|
    {
      "CallStack!B6" => fid,
      "CallStack!C6" => "main",
      "CallStack!D6" => 0,
      "CallStack!G6" => "✓",
    }
  end

  def test_array_alloc_obj_id_embeds_active_frame_id
    r = evaluate(
      source: ARRAY_SRC,
      writes: FRAME_SEED.call(7),
      locate: { aid: { sheet: "irep_main", contains: '"ary_" & MAX(CallStack_frame_id)' } },
      values: [:aid],
    )
    assert_match(/\Aary_7_\d+\z/, r[:values]["aid"].to_s,
      "ARRAY obj_id must embed the active frame_id")
  end

  def test_block_alloc_obj_id_embeds_active_frame_id
    r = evaluate(
      source: BLOCK_SRC,
      writes: FRAME_SEED.call(9),
      locate: { pid: { sheet: "irep_main", contains: '"proc_" & MAX(CallStack_frame_id)' } },
      values: [:pid],
    )
    assert_match(/\Aproc_9_\d+\z/, r[:values]["pid"].to_s,
      "BLOCK Proc obj_id must embed the active frame_id")
  end

  def test_block_closure_fid_paste_cell_resolves_to_active_frame_id
    r = evaluate(
      source: BLOCK_SRC,
      writes: FRAME_SEED.call(9),
      locate: { cfid: { sheet: "irep_main", contains: "=MAX(CallStack_frame_id)" } },
      values: [:cfid],
    )
    assert_equal 9, r[:values]["cfid"],
      "BLOCK closure_fid paste cell must resolve to the active frame_id"
  end
end
