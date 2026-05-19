require "tempfile"
require "open3"

class BytecodeParser
  MRBC_PATH = File.join(File.expand_path("../..", __dir__), "mruby", "bin", "mrbc")
  CORE_PATH = File.join(__dir__, "core_methods.rb")

  def initialize(source_path, optimize: false)
    @source_path = source_path
    @optimize = optimize
  end

  def parse
    parse_source(@source_path)
  end

  # Compile lib/core_methods.rb and return { "each" => <irep node>, ... }
  # for the requested method names — the real mruby bytecode for each
  # core method body, ready to be grafted into the program as a frame.
  def self.core_method_ireps(names, optimize: false)
    return {} if names.empty?
    tree = new(CORE_PATH, optimize: optimize).parse
    found = {}
    collect_method_ireps(tree, found)
    names.each_with_object({}) do |name, acc|
      node = found[name.to_s]
      raise "core method #{name.inspect} not found in #{CORE_PATH}" unless node
      acc[name.to_s] = node
    end
  end

  def self.collect_method_ireps(node, acc)
    return unless node
    node[:instructions].each do |inst|
      next unless %w[TDEF SDEF].include?(inst[:op])
      sym = inst[:args][1].to_s.sub(/^:/, "")
      idx = inst[:args].last.to_s =~ /^I\[(\d+)\]$/ ? $1.to_i : nil
      child = idx && node[:children][idx]
      acc[sym] = child if child && !sym.empty?
    end
    node[:children].each { |c| collect_method_ireps(c, acc) }
  end

  private

  def parse_source(path)
    output = compile(path)
    irep_texts = extract_irep_sections(output)
    ireps = irep_texts.map { |text| parse_irep(text) }
    build_tree(ireps)
  end

  def compile(path = @source_path)
    tmpfile = Tempfile.new(["mruby_out", ".mrb"])
    args = [MRBC_PATH, "--verbose"]
    args << "--no-optimize" unless @optimize
    args.push("-o", tmpfile.path, path)
    output, _status = Open3.capture2e(*args)
    tmpfile.close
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
