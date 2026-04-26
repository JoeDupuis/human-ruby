require_relative "opcodes/base"
Dir[File.join(__dir__, "opcodes", "*.rb")].each { |f| require f unless f.end_with?("base.rb") }

class VmGenerator
  def initialize(irep_tree)
    @irep = irep_tree
    @frames = []
    @frame_id_by_irep = {}
    walk(@irep, name: "main")
  end

  def generate_data
    {
      frames: @frames,
      object_heap_used: @frames.any? { |f| f[:steps].any? { |s| %w[GETIV SETIV].include?(s[:op]) } }
    }
  end

  private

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
      steps: build_steps(irep),
      children: irep[:children].map.with_index { |_, idx| { idx: idx, label: child_name_for(irep, idx, name) } }
    }
  end

  def build_steps(irep)
    irep[:instructions].map.with_index do |inst, i|
      handler_class = Opcodes.for(inst)
      if handler_class
        handler = handler_class.new(inst)
        body = handler.render
        signature = handler.signature
      else
        body = "(no handler for #{inst[:op]})"
        signature = inst_signature(inst)
      end
      {
        num: i + 1,
        addr: inst[:addr],
        line: inst[:line],
        op: inst[:op],
        signature: signature,
        body: body
      }
    end
  end

  def inst_signature(inst)
    [inst[:op], *(inst[:args] || [])].join(" ")
  end

  def child_name_for(parent_irep, idx, parent_name)
    parent_irep[:instructions].each do |inst|
      case inst[:op]
      when "TDEF"
        next unless parse_irep_index(inst[:args].last) == idx
        sym = inst[:args][1].to_s.sub(/^:/, "")
        return parent_name.start_with?("class ") ? "#{parent_name.sub('class ', '')}##{sym}" : "#{sym}"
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
        class_inst = parent_irep[:instructions].find { |i| %w[CLASS MODULE].include?(i[:op]) && i[:args][0] == inst[:args][0] }
        if class_inst
          name = class_inst[:args][1].to_s.sub(/^:/, "")
          return "class #{name}"
        end
        return "class_body_#{idx}"
      end
    end
    "child_#{idx}"
  end

  def parse_irep_index(arg)
    return nil unless arg
    arg =~ /^I\[(\d+)\]$/ ? $1.to_i : nil
  end
end
