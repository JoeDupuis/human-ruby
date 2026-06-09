require "minitest/autorun"
require "opcodes/base"

# Unit tests for the structural Substep API (the renderer-declared step type
# that replaces classify_op_fill's regex guess). col-A glyph is the single
# source of truth: static rows write a literal, flip rows write one =IF.
class TestSubstep < Minitest::Test
  # A bare Opcode instance just to reach the builder mixin.
  def builder
    Opcodes::Opcode.new(op: "TEST", args: [])
  end

  def test_step_types_table_is_exactly_the_five
    assert_equal %i[set del skip sync jump], Opcodes::STEP_TYPES.keys
    assert_equal "✎ SET",  Opcodes::STEP_TYPES[:set]
    assert_equal "• SKIP", Opcodes::STEP_TYPES[:skip]
  end

  def test_set_builder_static_col_a_is_a_literal_no_formula
    s = builder.set("Set R3 to:", "=Editable_R5", link: "{{NAV_REG:R3}}")
    assert_equal :set, s.type
    assert_equal "✎ SET", s.col_a            # literal — zero formulas
    refute s.col_a.start_with?("=")
    assert_equal "=Editable_R5", s.value
    assert_equal "{{NAV_REG:R3}}", s.link
  end

  def test_flip_col_a_is_a_single_if_evaluating_the_condition_once
    cond = 'AND(NOT(ISBLANK(Editable_R3)),LOWER(Editable_R3&"")=LOWER($D$7&""))'
    s = builder.set("Set R3 to:", "=Editable_R5",
                    link: "{{NAV_REG:R3}}", flip: { to: :skip, when: cond })
    assert_equal %{=IF(#{cond}, "• SKIP", "✎ SET")}, s.col_a
    assert_equal "• SKIP", s.flip_glyph
    assert_equal "✎ SET", s.glyph
  end

  def test_conditional_jump_declares_its_flip_no_regex_needed
    # JMPIF: base jump, flips to skip when the register is falsy — the case the
    # old "both branches => purple" regex sniff got backwards.
    falsy = 'OR(ISBLANK(Editable_R3),Editable_R3=FALSE,Editable_R3="false",Editable_R3="nil")'
    s = builder.jump("Skip to step 12", link: "{{STEP_LINK:12}}",
                     flip: { to: :skip, when: falsy })
    assert_equal %{=IF(#{falsy}, "• SKIP", "➜ JUMP")}, s.col_a
  end

  def test_skip_forbids_a_link_taxonomy_enforced
    s = builder.skip("`R3` already holds this — continue ↓")
    assert_equal :skip, s.type
    assert_equal "", s.link
    assert_equal "", s.value
  end

  def test_del_and_sync_force_quick_copy_x
    assert_equal "x", builder.del("Clear R3", link: "{{NAV_REG:R3}}").value
    assert_equal "x", builder.sync("Copy the Returning column", link: "{{NAV_RETURNING}}").value
  end

  def test_unknown_type_raises
    err = assert_raises(ArgumentError) { Opcodes::Substep.new(type: :wat, desc: "x") }
    assert_match(/unknown step type/, err.message)
  end

  def test_flip_with_leading_equals_when_raises
    assert_raises(ArgumentError) do
      builder.set("d", "v", flip: { to: :skip, when: "=A1>0" })
    end
  end

  def test_flip_with_unknown_target_raises
    assert_raises(ArgumentError) do
      builder.set("d", "v", flip: { to: :nope, when: "A1>0" })
    end
  end

  def test_flip_validation_survives_opcode_class_shadowing
    # module Opcodes defines opcode classes named Hash, String, Array, etc.
    # (lib/opcodes/hash.rb -> Opcodes::Hash). Inside Substep#initialize a bare
    # `Hash`/`String` resolves to those, breaking is_a?. Load every opcode here
    # so this test reproduces that condition on its own — a valid flip must still
    # build. (Regression: it raised "flip must be {...}" once opcodes were loaded.)
    Dir[File.expand_path("../lib/opcodes/*.rb", __dir__)].each { |f| require f unless f.end_with?("base.rb") }
    s = builder.set("Set R3 to:", "5", link: "{{NAV_REG:R3}}",
                    flip: { to: :skip, when: "AND(NOT(ISBLANK(Editable_R3)),Editable_R3=5)" })
    assert_equal %{=IF(AND(NOT(ISBLANK(Editable_R3)),Editable_R3=5), "• SKIP", "✎ SET")}, s.col_a
  end

  def test_to_h_is_string_keyed_wire_record
    s = builder.set("Set R3 to:", "=Editable_R5", link: "{{NAV_REG:R3}}")
    h = s.to_h
    assert_equal "set", h["type"]
    assert_equal "✎ SET", h["col_a"]
    assert_equal "=Editable_R5", h["value"]
    assert_equal "{{NAV_REG:R3}}", h["link"]
    assert_nil h["flip_glyph"]
    assert_equal [], h["paste"]
  end
end
