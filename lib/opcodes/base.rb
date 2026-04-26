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

    def initialize(inst)
      @inst = inst
      @op = inst[:op]
      @args = inst[:args] || []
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

    def reg_at(reg, offset)
      m = reg.to_s.match(/^R(\d+)$/)
      raise "expected register, got #{reg.inspect}" unless m
      "R#{m[1].to_i + offset}"
    end
  end
end
