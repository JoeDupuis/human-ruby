require "set"
require_relative "opcodes/base"
Dir[File.join(__dir__, "opcodes", "*.rb")].each { |f| require f unless f.end_with?("base.rb") }

class VmGenerator
  HEAP_OPS = %w[GETIV SETIV CLASS MODULE METHOD OCLASS SCLASS SDEF TDEF DEF KARG KEY_P KEYEND HASH HASHADD HASHCAT].freeze
  STRING_OPS = %w[STRING STRCAT].freeze
  ARRAY_OPS = %w[ARRAY ARYCAT ARYPUSH ARYSPLAT ASET AREF APOST].freeze
  HASH_OPS = %w[HASH HASHADD HASHCAT].freeze
  SEND_OPS = %w[SEND SENDB SSEND SSENDB SEND0 SSEND0 SENDB0 SSENDB0 SUPER].freeze

  def initialize(irep_tree)
    @irep = irep_tree
    @frames = []
    @frame_id_by_irep = {}
    walk(@irep, name: "main")
    @scan = scan_program
  end

  def generate_data
    {
      frames: @frames,
      scan: @scan,
      object_heap_used: @scan[:uses_object_heap]
    }
  end

  private

  def scan_program
    ivars = Set.new
    classes = []
    max_nregs = 0
    uses_heap = false
    uses_strings = false
    uses_arrays = false
    uses_hashes = false

    @frames.each do |frame|
      max_nregs = frame[:nregs] if frame[:nregs] > max_nregs
      frame[:steps].each do |s|
        op = s[:op]
        uses_heap ||= HEAP_OPS.include?(op)
        uses_strings ||= STRING_OPS.include?(op)
        uses_arrays ||= ARRAY_OPS.include?(op)
        uses_hashes ||= HASH_OPS.include?(op)

        case op
        when "GETIV"
          name = s[:signature].split(/\s+/)[2]
          ivars << name.to_sym if name
        when "SETIV"
          name = s[:signature].split(/\s+/)[1]
          ivars << name.to_sym if name
        when "CLASS"
          name = s[:signature].split(/\s+/)[2]
          classes << name.to_s.sub(/^:/, "") if name
        end
      end
    end

    {
      ivar_names: ivars,
      class_names: classes,
      max_nregs: max_nregs,
      total_ireps: @frames.length,
      uses_object_heap: uses_heap,
      uses_strings: uses_strings,
      uses_arrays: uses_arrays,
      uses_hashes: uses_hashes
    }
  end


  def walk(irep, name:)
    frame_id = @frames.length
    @frame_id_by_irep[irep.object_id] = frame_id

    @frames << build_frame(irep, name, frame_id)

    irep[:children].each_with_index do |child, idx|
      child_name = child_name_for(irep, idx, name)
      walk(child, name: child_name)
    end
  end

  def build_frame(irep, name, frame_id)
    {
      id: frame_id,
      name: name,
      nregs: irep[:nregs],
      nlocals: irep[:nlocals],
      local_vars: irep[:local_vars],
      pool: irep[:pools],
      symbols: irep[:symbols] || [],
      steps: build_steps(irep, irep_name: name),
      children: irep[:children].map.with_index { |_, idx| { idx: idx, label: child_name_for(irep, idx, name) } }
    }
  end

  def build_steps(irep, irep_name:)
    children = irep[:children].map.with_index { |_, idx| { idx: idx, label: child_name_for(irep, idx, irep_name) } }
    addr_to_step_num = build_addr_to_step_num(irep[:instructions])
    steps = []
    display_num = 1
    irep[:instructions].each_with_index do |inst, i|
      handler_class = Opcodes.for(inst)
      if handler_class
        context = {
          irep_name: irep_name,
          frame_nregs: irep[:nregs],
          local_vars: irep[:local_vars],
          step_index: i,
          display_num: display_num,
          children: children,
          addr_to_step_num: addr_to_step_num,
          pool: irep[:pools],
          scan: nil
        }
        handler = handler_class.new(inst, context)
        body = handler.render
        signature = handler.signature
      else
        body = "(no handler for #{inst[:op]})"
        signature = inst_signature(inst)
      end
      steps << {
        num: display_num,
        addr: inst[:addr],
        line: inst[:line],
        op: inst[:op],
        signature: signature,
        body: body
      }
      display_num += 1

      if frame_changing_send?(inst)
        dest = inst[:args] && inst[:args][0]
        steps << {
          num: display_num,
          addr: nil,
          line: inst[:line],
          op: "RESUME",
          signature: "(post-return)",
          body: "Refresh after the callee returns. Copy the Initial column (gray, formula-driven) into the Editable column (yellow) for every register row — the return value is now in #{dest}.\t\t{{NAV_INITIAL}}",
          synthetic: true
        }
        display_num += 1
      end
    end
    steps
  end

  def inst_signature(inst)
    [inst[:op], *(inst[:args] || [])].join(" ")
  end

  def build_addr_to_step_num(instructions)
    map = {}
    num = 1
    instructions.each do |inst|
      map[inst[:addr]] = num
      num += 1
      num += 1 if frame_changing_send?(inst)
    end
    map
  end

  BLOCK_SEND_OPS = %w[SENDB SSENDB SENDB0 SSENDB0].freeze

  def frame_changing_send?(inst)
    return false unless SEND_OPS.include?(inst[:op])
    return true if inst[:op] == "SUPER"
    method_arg = inst[:args] && inst[:args][1]
    return true unless method_arg
    key = method_arg.to_s.sub(/^:/, "")
    table = BLOCK_SEND_OPS.include?(inst[:op]) \
      ? Opcodes::SendPrimitives::ITERATION_PRIMITIVES \
      : Opcodes::SendPrimitives::PRIMITIVES
    !table.key?(key)
  end

  def child_name_for(parent_irep, idx, parent_name)
    parent_irep[:instructions].each_with_index do |inst, pos|
      case inst[:op]
      when "TDEF"
        next unless parse_irep_index(inst[:args].last) == idx
        sym = inst[:args][1].to_s.sub(/^:/, "")
        owner = parent_name.sub(/^(class|module) /, "")
        return owner == parent_name ? sym.to_s : "#{owner}##{sym}"
      when "SDEF"
        next unless parse_irep_index(inst[:args].last) == idx
        sym = inst[:args][1].to_s.sub(/^:/, "")
        return "self.#{sym}"
      when "METHOD"
        next unless parse_irep_index(inst[:args][1]) == idx
        return "method_#{idx}"
      when "BLOCK"
        next unless parse_irep_index(inst[:args][1]) == idx
        return "block_#{idx}"
      when "LAMBDA"
        next unless parse_irep_index(inst[:args][1]) == idx
        return "lambda_#{idx}"
      when "EXEC"
        next unless parse_irep_index(inst[:args][1]) == idx
        return exec_label(parent_irep, pos, inst[:args][0], idx)
      end
    end
    "child_#{idx}"
  end

  def exec_label(parent_irep, exec_pos, target_reg, idx)
    parent_irep[:instructions][0...exec_pos].reverse_each do |i|
      case i[:op]
      when "CLASS"
        next unless i[:args][0] == target_reg
        return "class #{i[:args][1].to_s.sub(/^:/, "")}"
      when "MODULE"
        next unless i[:args][0] == target_reg
        return "module #{i[:args][1].to_s.sub(/^:/, "")}"
      when "SCLASS"
        next unless i[:args][0] == target_reg
        return "singleton_of_#{target_reg}"
      end
    end
    "class_body_#{idx}"
  end

  def parse_irep_index(arg)
    return nil unless arg
    arg =~ /^I\[(\d+)\]$/ ? $1.to_i : nil
  end
end
