require "tempfile"
require "open3"

class BytecodeParser
  MRBC_PATH = File.join(File.expand_path("../..", __dir__), "mruby", "bin", "mrbc")

  def initialize(source_path, optimize: false)
    @source_path = source_path
    @optimize = optimize
  end

  def parse
    output = compile
    irep_texts = extract_irep_sections(output)
    ireps = irep_texts.map { |text| parse_irep(text) }
    build_tree(ireps)
  end

  private

  def compile
    tmp_dir = File.join(File.dirname(__FILE__), "..", "tmp")
    Dir.mkdir(tmp_dir) unless Dir.exist?(tmp_dir)
    tmpfile = Tempfile.new(["mruby_out", ".mrb"], tmp_dir)
    args = [MRBC_PATH, "--verbose"]
    args << "--no-optimize" unless @optimize
    args.push("-o", tmpfile.path, @source_path)
    output, _status = Open3.capture2e(*args)
    tmpfile.unlink
    output
  end

  def extract_irep_sections(output)
    sections = []
    current = nil
    output.each_line do |line|
      if line.start_with?("irep ")
        sections << current if current
        current = +""
      end
      current << line if current
    end
    sections << current if current
    sections
  end

  def parse_irep(text)
    lines = text.lines
    header = parse_header(lines.first)
    local_vars = {}
    catch_handlers = []
    file = nil
    instructions = []

    i = 1
    if i < lines.length && lines[i].strip == "local variable names:"
      i += 1
      while i < lines.length && lines[i] =~ /^\s+R(\d+):(\S+)/
        local_vars[$1.to_i] = $2
        i += 1
      end
    end

    while i < lines.length && lines[i] =~ /^catch type:\s*(\S+)\s+begin:\s*(\d+)\s+end:\s*(\d+)\s+target:\s*(\d+)/
      catch_handlers << { type: $1.to_sym, begin: $2.to_i, end: $3.to_i, target: $4.to_i }
      i += 1
    end

    if i < lines.length && lines[i] =~ /^file:\s*(.+)/
      file = $1.strip
      i += 1
    end

    while i < lines.length
      inst = parse_instruction(lines[i])
      instructions << inst if inst
      i += 1
    end

    pools = extract_pools(instructions)
    symbols = extract_symbols(instructions)

    {
      nregs: header[:nregs],
      nlocals: header[:nlocals],
      pools: pools,
      symbols: symbols,
      local_vars: local_vars,
      catch_handlers: catch_handlers,
      file: file,
      instructions: instructions,
      children: [],
      _reps: header[:reps]
    }
  end

  def parse_header(line)
    m = line.match(/nregs=(\d+)\s+nlocals=(\d+)\s+pools=(\d+)\s+syms=(\d+)\s+reps=(\d+)\s+ilen=(\d+)/)
    {
      nregs: m[1].to_i,
      nlocals: m[2].to_i,
      pools: m[3].to_i,
      syms: m[4].to_i,
      reps: m[5].to_i,
      ilen: m[6].to_i
    }
  end

  def parse_instruction(line)
    m = line.match(/^\s+(\d+)\s+(\d+)\s+(\S+)(.*)$/)
    return nil unless m

    rest = m[4]
    comment = nil

    if rest =~ /\t;\s?(.*)/
      comment = $1
      rest = rest[0...$~.begin(0)]
    elsif rest =~ /;\s?(.*)/
      comment = $1
      rest = rest[0...$~.begin(0)]
    end

    tokens = rest.split(/\t+/).map(&:strip).reject(&:empty?)

    args = []
    tokens.each do |token|
      if token =~ /^(.+?)\s+(\(.*\))$/
        args << $1
        comment ||= $2
      elsif token =~ /^\(R\d+\)$/
        args << token
      elsif token =~ /^\(.*\)$/
        comment ||= token
      else
        args << token
      end
    end

    {
      line: m[1].to_i,
      addr: m[2].to_i,
      op: m[3],
      args: args,
      comment: comment
    }
  end

  def extract_pools(instructions)
    pool_map = {}
    instructions.each do |inst|
      inst[:args].each do |arg|
        next unless arg =~ /^L\[(\d+)\]$/
        idx = $1.to_i
        pool_map[idx] = inst[:comment] unless pool_map.key?(idx)
      end
    end
    max_idx = pool_map.keys.max
    return [] unless max_idx
    (0..max_idx).map { |i| pool_map[i] || "" }
  end

  def extract_symbols(instructions)
    syms = []
    instructions.each do |inst|
      inst[:args].each do |arg|
        next unless arg =~ /^:(.+)$/
        sym = $1.to_sym
        syms << sym unless syms.include?(sym)
      end
    end
    syms
  end

  def build_tree(ireps)
    return nil if ireps.empty?
    idx = [0]
    build_node(ireps, idx)
  end

  def build_node(ireps, idx)
    node = ireps[idx[0]]
    idx[0] += 1
    reps = node.delete(:_reps)
    reps.times do
      child = build_node(ireps, idx)
      node[:children] << child
    end
    node
  end
end
