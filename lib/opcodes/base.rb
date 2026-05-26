module Opcodes
  REGISTRY = {}

  def self.register(klass)
    name = klass.opcode_name
    raise "Opcode #{klass} did not declare `handles \"NAME\"`" unless name
    if REGISTRY.key?(name) && REGISTRY[name] != klass
      raise "Two opcode classes claim #{name}: #{REGISTRY[name]} and #{klass}"
    end
    REGISTRY[name] = klass
  end

  def self.for(inst)
    REGISTRY[inst[:op]]
  end

  def self.handled?(op_name)
    REGISTRY.key?(op_name)
  end

  class Opcode
    attr_reader :inst, :args, :op

    def self.handles(name)
      @opcode_name = name
      Opcodes.register(self)
    end

    def self.opcode_name
      @opcode_name
    end

    def self.description(text = nil)
      @description = text if text
      @description
    end

    def initialize(inst, context = nil)
      @inst = inst
      @op = inst[:op]
      @args = inst[:args] || []
      @context = context || {}
    end

    def irep_name
      @context[:irep_name]
    end

    def frame_nregs
      @context[:frame_nregs]
    end

    def local_vars
      @context[:local_vars] || {}
    end

    def step_index
      @context[:step_index]
    end

    def children
      @context[:children] || []
    end

    def captured_slots
      @context[:captured_slots] || []
    end

    def previous_instruction
      @context[:previous_instruction]
    end

    # Returns a lambda that produces a reference to Editable_R<n> that is
    # safe to embed in a formula which may be pasted to another sheet.
    # Editable_R<n> is sheet-scoped to its irep sheet — without a sheet
    # qualifier the reference doesn't resolve cross-sheet. Falls back to
    # the un-qualified form when irep_name is unknown (e.g. unit tests
    # that don't pass a context).
    def qualified_editable_ref
      name = irep_name.to_s
      if name.empty?
        ->(reg) { "Editable_R#{reg}" }
      else
        sheet_q = "'irep_#{name.gsub("'", "''")}'"
        ->(reg) { "#{sheet_q}!Editable_R#{reg}" }
      end
    end

    def pool
      @context[:pool] || []
    end

    def child_irep_name(arg)
      idx = arg.to_s.sub(/^I\[(\d+)\]$/, '\1').to_i
      child = children[idx]
      child ? child[:label] : nil
    end

    def step_number
      return @context[:display_num] if @context[:display_num]
      idx = step_index
      idx ? idx + 1 : nil
    end

    def scan
      @context[:scan] || {}
    end

    def signature
      [@op, *@args].join(" ")
    end

    def description
      self.class.description.to_s
    end

    def render
      raise NotImplementedError, "#{self.class} must implement #render"
    end

    def step_for_address(addr)
      map = @context[:addr_to_step_num] || {}
      key = addr.is_a?(Integer) ? addr : addr.to_s.to_i
      map[key]
    end

    def kwargs_register
      pair = local_vars.find { |_, name| name.to_s == "**" }
      pair && pair.first.to_i
    end

    def reg_at(reg, offset)
      m = reg.to_s.match(/^R(\d+)$/)
      raise "expected register, got #{reg.inspect}" unless m
      "R#{m[1].to_i + offset}"
    end

    # Excel expression (no leading `=`) that yields the register's value, or
    # a helpful hint when the register is empty. Composes inside other
    # formulas. Prepend `=` when using as a standalone value cell.
    def reg_value_or_hint_expr(reg)
      reg_n = reg.to_s.sub(/^R/, "")
      %{IF(ISBLANK(Editable_R#{reg_n}), "(#{reg} is empty — sync frame entry first)", Editable_R#{reg_n})}
    end

    # Standalone formula version (with leading `=`) for value cells.
    def reg_value_or_hint(reg)
      "=#{reg_value_or_hint_expr(reg)}"
    end

    def parse_send_arity(arg)
      n_str, nk_str = arg.to_s.split("|", 2)
      n = n_str.sub(/^n=/, "")
      n_val = n == "*" ? :splat : n.to_i
      nk = nk_str&.sub(/^nk=/, "")
      nk_val = nk.nil? ? 0 : (nk == "*" ? :splat : nk.to_i)
      [n_val, nk_val]
    end

    def positional_arg_phrase(arity, first_reg)
      n, _nk = arity
      case n
      when :splat then "a splatted array of args (the array sits in #{first_reg})"
      when 0 then "no positional args"
      when 1 then "1 positional arg in #{first_reg}"
      else "#{n} positional args in #{first_reg}..#{reg_at(first_reg, n - 1)}"
      end
    end

    def keyword_arg_phrase(arity)
      _n, nk = arity
      case nk
      when :splat then ", plus a splatted keyword-args dict"
      when 0 then ""
      else ", plus #{nk} keyword pair#{nk == 1 ? "" : "s"}"
      end
    end
  end
end
