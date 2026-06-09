require "set"
require_relative "opcodes/base"
require_relative "bytecode_parser"
require_relative "human_ruby/extensions"
Dir[File.join(__dir__, "opcodes", "*.rb")].each { |f| require f unless f.end_with?("base.rb") }

class VmGenerator
  HEAP_OPS = %w[GETIV SETIV CLASS MODULE METHOD OCLASS SCLASS SDEF TDEF DEF KARG KEY_P KEYEND HASH HASHADD HASHCAT BLOCK LAMBDA RANGE_INC RANGE_EXC].freeze
  STRING_OPS = %w[STRING STRCAT].freeze
  ARRAY_OPS = %w[ARRAY ARYCAT ARYPUSH ARYSPLAT ASET AREF APOST].freeze
  HASH_OPS = %w[HASH HASHADD HASHCAT].freeze
  SEND_OPS = %w[SEND SENDB SSEND SSENDB SEND0 SSEND0 SENDB0 SSENDB0 SUPER].freeze

  # Core mrblib methods we faithfully step into. method name => the
  # built-in class that owns it (and the irep/frame name we give it,
  # which equals the method name). Compiled from lib/core_methods.rb and
  # grafted in as real frames; the owning class is pre-seeded on the
  # ObjectHeap so the normal SEND class-chain lookup resolves it.
  CORE_STEPPED = {
    "each"    => { owner: "Array", irep: "each" },
    "__slice" => { owner: "Array", irep: "__slice" },
    "times"   => { owner: "Integer", irep: "times" }
  }.freeze

  def initialize(irep_tree, segment_frames: 0)
    @irep = irep_tree
    @segment_frames = segment_frames.to_i
    @frames = []
    @frame_id_by_irep = {}
    @builtin_heap_seed = []
    walk(@irep, name: "main")
    stitch_core_methods
    @scan = scan_program
  end

  def generate_data
    {
      frames: @frames,
      scan: @scan,
      object_heap_used: @scan[:uses_object_heap],
      builtin_heap_seed: @builtin_heap_seed
    }
  end

  private

  # Find SEND-family calls in the (already-walked) user frames whose
  # method is a stepped core method, compile those core bodies, graft
  # each as a top-level frame, and pre-seed its owning built-in class
  # on the ObjectHeap.
  # True when a step's structured substeps contain `marker` anywhere in
  # desc/value/link/paste. Used to detect the synthetic `:__slice` dispatch
  # carried by a renderer's substeps.
  def step_mentions?(step, marker)
    subs = step[:substeps]
    return false unless subs.is_a?(Array)
    subs.any? do |sub|
      [sub["desc"], sub["value"], sub["link"], *(sub["paste"] || [])].any? do |cell|
        cell.is_a?(String) && cell.include?(marker)
      end
    end
  end

  def stitch_core_methods
    needed = []
    @frames.each do |frame|
      frame[:steps].each do |s|
        if SEND_OPS.include?(s[:op])
          sym = s[:signature].to_s.split(/\s+/)[2].to_s.sub(/^:/, "")
          needed << sym if CORE_STEPPED.key?(sym) && !needed.include?(sym)
        end
        # GETIDX / SEND :[] with a Range arg dispatches to Array#__slice
        # via the render_slice flow — same mechanic as :each (the SEND
        # ritual is emitted from the renderer, not the bytecode). The
        # `:__slice` marker rides in the renderer's structured substeps.
        if step_mentions?(s, ":__slice")
          needed << "__slice" unless needed.include?("__slice")
        end
      end
    end
    return if needed.empty?

    ireps = BytecodeParser.core_method_ireps(needed)
    seeded_classes = Set.new
    needed.each do |name|
      info = CORE_STEPPED[name]
      walk(ireps[name], name: info[:irep])
      owner = info[:owner]
      class_obj = "obj_#{owner}"
      unless seeded_classes.include?(owner)
        @builtin_heap_seed << [class_obj, "name", owner, "Class"]
        seeded_classes << owner
      end
      @builtin_heap_seed << [class_obj, ":#{name}", info[:irep], "Class"]
    end
  end

  def scan_program
    ivars = Set.new
    classes = []
    max_nregs = 0
    uses_heap = false
    uses_strings = false
    uses_arrays = false
    uses_hashes = false
    uses_argv = false
    uses_stdin = false
    uses_extension = false

    @frames.each do |frame|
      max_nregs = frame[:nregs] if frame[:nregs] > max_nregs
      frame[:steps].each_with_index do |s, i|
        op = s[:op]
        uses_heap ||= HEAP_OPS.include?(op)
        uses_strings ||= STRING_OPS.include?(op)
        uses_arrays ||= ARRAY_OPS.include?(op)
        uses_hashes ||= HASH_OPS.include?(op)

        if SEND_OPS.include?(op)
          method = s[:signature].to_s.split(/\s+/)[2]
          uses_stdin = true if method == ":gets"
          uses_extension ||= matches_registered_extension?(frame[:steps], i)
        end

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
        when "GETCONST"
          name = s[:signature].split(/\s+/)[2]
          uses_argv = true if name == "ARGV"
        end
      end
    end

    {
      ivar_names: ivars,
      class_names: classes,
      max_nregs: max_nregs,
      total_ireps: @frames.length,
      uses_object_heap: uses_heap || uses_arrays || uses_argv,
      uses_strings: uses_strings,
      uses_arrays: uses_arrays,
      uses_hashes: uses_hashes,
      uses_argv: uses_argv,
      uses_stdin: uses_stdin,
      uses_extension: uses_extension
    }
  end

  # True when the SEND-family step at `steps[i]` would dispatch to a
  # registered extension — i.e. the most recent prior step that *wrote*
  # the SEND's receiver register was a GETCONST/GETMCNST loading a
  # class-name constant, and the (Class, method, arity) tuple matches an
  # entry in HumanRuby::Extensions. Mirrors the receiver-class lookbehind
  # that `render_extension` uses at render time so the Extension sheet is
  # only built when at least one call site will actually emit a extension
  # ritual. Walks past intervening arg loads (e.g. STRING R3) because
  # those don't clobber the receiver register.
  def matches_registered_extension?(steps, i)
    return false if i.zero?
    send_parts = steps[i][:signature].to_s.split(/\s+/)
    send_dest = send_parts[1]
    method_sym = send_parts[2]
    arity_str = send_parts[3]
    return false unless send_dest && method_sym && arity_str
    method_name = method_sym.to_s.sub(/^:/, "").to_sym
    arity = arity_str.sub(/^n=/, "").split("|").first
    return false unless arity =~ /\A\d+\z/
    arity_n = arity.to_i

    (i - 1).downto(0) do |k|
      prev = steps[k]
      prev_parts = prev[:signature].to_s.split(/\s+/)
      next unless prev_parts[1] == send_dest
      return false unless %w[GETCONST GETMCNST].include?(prev[:op])
      const_name = prev_parts[2].to_s.sub(/^:/, "")
      return !HumanRuby::Extensions.lookup(receiver_class: const_name, method: method_name, arity: arity_n).nil?
    end
    false
  end


  def walk(irep, name:)
    frame_id = @frames.length
    @frame_id_by_irep[irep.object_id] = frame_id

    # Resolve child names with global uniqueness BEFORE building this
    # frame, so build_frame's children list and the recursive walk both
    # use the same disambiguated names. Two child lambdas at idx 0 of
    # their respective parents would both get "lambda_0" — colliding in
    # the Registry and on ObjectHeap. The ~N suffix added here is what
    # makes VLOOKUP("lambda_0~2", Registry_IREPs, ...) find the inner
    # body instead of falling back to the outer.
    child_labels = irep[:children].map.with_index do |_, idx|
      unique_child_name(irep, idx, name)
    end

    @frames << build_frame(irep, name, frame_id, child_labels)

    irep[:children].each_with_index do |child, idx|
      walk(child, name: child_labels[idx])
    end
  end

  def unique_child_name(parent_irep, idx, parent_name)
    raw = child_name_for(parent_irep, idx, parent_name)
    @seen_irep_names ||= {}
    if @seen_irep_names.key?(raw)
      @seen_irep_names[raw] += 1
      # Use a double underscore — `~` is what Excel's safe_sheet_name
      # uses for duplicate-sheet auto-disambiguation, but `~` inside
      # HYPERLINK URLs (`#'sheet'!cell`) and INDIRECT-built references
      # has surfaced "Reference isn't valid" errors in some Excel
      # builds. `__` is plain-ASCII safe everywhere.
      "#{raw}__#{@seen_irep_names[raw]}"
    else
      @seen_irep_names[raw] = 1
      raw
    end
  end

  def build_frame(irep, name, frame_id, child_labels = nil)
    child_labels ||= irep[:children].map.with_index { |_, idx| child_name_for(irep, idx, name) }
    captured_slots = compute_captured_slots(irep)
    {
      id: frame_id,
      name: name,
      nregs: irep[:nregs],
      nlocals: irep[:nlocals],
      local_vars: irep[:local_vars],
      pool: irep[:pools],
      symbols: irep[:symbols] || [],
      captured_slots: captured_slots,
      steps: build_steps(irep, irep_name: name, captured_slots: captured_slots, child_labels: child_labels),
      children: child_labels.map.with_index { |label, idx| { idx: idx, label: label } }
    }
  end

  # Slots in this irep's locals that are referenced by direct-child
  # closures via GETUPVAR/SETUPVAR at depth=0. These are the slots whose
  # values must be snapshotted into an env on ObjectHeap at this frame's
  # RETURN (so the captured Procs can keep reading/writing them after
  # the frame is gone). MVP: depth=0 from direct children only.
  def compute_captured_slots(parent_irep)
    slots = []
    parent_irep[:children].each do |child|
      child[:instructions].each do |inst|
        next unless ["GETUPVAR", "SETUPVAR"].include?(inst[:op])
        depth = inst[:args][2].to_i
        next unless depth.zero?
        slot = inst[:args][1].to_i
        slots << slot unless slots.include?(slot)
      end
    end
    slots.sort
  end

  def build_steps(irep, irep_name:, captured_slots: [], child_labels: nil)
    child_labels ||= irep[:children].map.with_index { |_, idx| child_name_for(irep, idx, irep_name) }
    children = child_labels.map.with_index { |label, idx| { idx: idx, label: label } }
    addr_to_step_num = build_addr_to_step_num(irep[:instructions])
    steps = []
    display_num = 1
    instructions = irep[:instructions]
    instructions.each_with_index do |inst, i|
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
          captured_slots: captured_slots,
          previous_instruction: i > 0 ? irep[:instructions][i - 1] : nil,
          instructions: irep[:instructions],
          instruction_index: i,
          segment_frames: @segment_frames,
          scan: nil
        }
        handler = handler_class.new(inst, context)
        rendered = handler.render
        signature = handler.signature
      else
        # No registered renderer — emit a structured no-op so the step still
        # carries a valid type glyph. Every renderer returns Array<Substep>;
        # there is no legacy String body path anymore.
        rendered = [Opcodes::Substep.new(type: :skip, desc: "(no handler for #{inst[:op]})")]
        signature = inst_signature(inst)
      end
      steps << {
        num: display_num,
        addr: inst[:addr],
        line: inst[:line],
        op: inst[:op],
        signature: signature,
        substeps: rendered.map(&:to_h)
      }
      display_num += 1

      if frame_changing?(inst, prev: i > 0 ? instructions[i - 1] : nil, instructions: instructions, index: i)
        dest = inst[:args] && inst[:args][0]
        resume_sync = Opcodes::Substep.new(
          type: :sync,
          desc: "Refresh after the callee returns. Copy the Initial column (gray, formula-driven) into the Editable column (yellow) for every register row — the return value is now in #{dest}.",
          value: "",
          link: "{{NAV_INITIAL}}",
          paste: []
        )
        steps << {
          num: display_num,
          addr: nil,
          line: inst[:line],
          op: "RESUME",
          signature: "(post-return)",
          substeps: [resume_sync.to_h],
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
    instructions.each_with_index do |inst, i|
      map[inst[:addr]] = num
      num += 1
      num += 1 if frame_changing?(inst, prev: i > 0 ? instructions[i - 1] : nil, instructions: instructions, index: i)
    end
    map
  end

  def frame_changing?(inst, prev: nil, instructions: nil, index: nil)
    return true if inst[:op] == "BLKCALL"
    return true if getidx_range_slice?(inst, prev)
    return true if send_aref_range_slice?(inst, prev)
    return false if dispatches_to_registered_extension?(inst, instructions, index)
    frame_changing_send?(inst)
  end

  # Extensions dispatched via the registry are *inlined* — `render_extension`
  # emits substeps that pause + read back, but no real frame is pushed
  # on CallStack/VMStack. So the standard "RESUME after RETURN" sync
  # would overwrite R[dest] with the stale VMStack value. Skip the
  # frame-change for any SEND-family op whose receiver register's most
  # recent writer is a GETCONST/GETMCNST whose constant + (method, arity)
  # tuple is registered in HumanRuby::Extensions. Mirrors the renderer's
  # lookbehind in `SendPrimitives#const_class_for_receiver`.
  def dispatches_to_registered_extension?(inst, instructions, index)
    return false unless instructions && index && SEND_OPS.include?(inst[:op])
    method_arg = inst[:args] && inst[:args][1]
    return false unless method_arg
    method_name = method_arg.to_s.sub(/^:/, "").to_sym
    arity_arg = inst[:args] && inst[:args][2]
    arity_str = arity_arg.to_s.sub(/^n=/, "").split("|").first
    return false unless arity_str =~ /\A\d+\z/
    arity_n = arity_str.to_i
    recv_reg = inst[:args][0].to_s
    (index - 1).downto(0) do |k|
      prev_inst = instructions[k]
      prev_dest = prev_inst[:args] && prev_inst[:args][0]
      next unless prev_dest.to_s == recv_reg
      return false unless %w[GETCONST GETMCNST].include?(prev_inst[:op])
      const_name = prev_inst[:args][1].to_s.sub(/^:/, "")
      return !HumanRuby::Extensions.lookup(receiver_class: const_name, method: method_name, arity: arity_n).nil?
    end
    false
  end

  RANGE_BUILDERS = %w[RANGE_INC RANGE_EXC].freeze

  # GETIDX R[a] R[b] where R[b] was just set by RANGE_INC/RANGE_EXC:
  # the renderer dispatches to Array#__slice, which is a real method
  # call and therefore frame-changing.
  def getidx_range_slice?(inst, prev)
    return false unless inst[:op] == "GETIDX"
    return false unless prev && RANGE_BUILDERS.include?(prev[:op])
    idx_arg = inst[:args] && inst[:args][1].to_s.delete("()")
    prev_dest = prev[:args] && prev[:args][0].to_s
    idx_arg && prev_dest && idx_arg == prev_dest
  end

  # SEND R[a] :[] n=1 with the index register just set by RANGE_*:
  # same dispatch as GETIDX. (mrbc emits SEND :[] for the non-optimized
  # path; render_aref routes Range-arg calls to the slice flow.)
  def send_aref_range_slice?(inst, prev)
    return false unless SEND_OPS.include?(inst[:op])
    return false unless prev && RANGE_BUILDERS.include?(prev[:op])
    return false unless inst[:args] && inst[:args][1].to_s == ":[]"
    a = inst[:args][0].to_s.sub(/^R/, "").to_i
    prev_dest = prev[:args] && prev[:args][0].to_s
    prev_dest == "R#{a + 1}"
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
