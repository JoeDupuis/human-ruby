class AnswerReader
  def initialize(worksheet_text)
    @text = worksheet_text
  end

  def read
    {
      output: extract_output,
      registers: extract_registers,
      inputs_consumed: extract_inputs
    }
  end

  def output
    extract_output
  end

  def registers
    extract_registers
  end

  def inputs_consumed
    extract_inputs
  end

  private

  def extract_output
    lines = @text.lines
    output_idx = lines.index { |l| l.strip =~ /^##\s+Output Sheet/ }
    return "" unless output_idx

    result = []
    (output_idx + 1...lines.length).each do |i|
      line = lines[i]
      break if line.strip =~ /^##/
      stripped = line.rstrip
      next if stripped =~ /^\(Write here when/
      result << stripped unless stripped.empty? && result.empty?
    end

    result.join("\n").rstrip
  end

  def extract_registers
    lines = @text.lines
    reg_idx = lines.index { |l| l.strip =~ /^##\s+Your Boxes/ }
    return {} unless reg_idx

    regs = {}
    (reg_idx + 1...lines.length).each do |i|
      line = lines[i].strip
      break if line =~ /^##/
      next if line =~ /^\|[-\s|]+\|$/ || line =~ /^\|\s*Box\s*\|/
      next unless line =~ /^\|/

      cols = line.split("|")
      next unless cols.length >= 4

      box = cols[1].strip
      value = cols[3].strip
      regs[box] = value unless value.empty?
    end

    regs
  end

  def extract_inputs
    lines = @text.lines
    input_idx = lines.index { |l| l.strip =~ /^##\s+Input Values/ }
    return [] unless input_idx

    inputs = []
    (input_idx + 1...lines.length).each do |i|
      line = lines[i].strip
      break if line =~ /^##/
      next if line =~ /^\(Pre-filled/
      if line =~ /^\d+\.\s+(.+)$/
        inputs << $1
      end
    end

    inputs
  end
end
