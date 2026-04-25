class InstructionGenerator
  INPUT_METHODS = %i[gets readline readlines].freeze
  OUTPUT_METHODS = %i[puts print p].freeze
  ITERATION_METHODS = %i[each map collect select filter reject detect find
                         times each_with_index each_with_object flat_map
                         each_slice each_cons].freeze
  LETTERS = ("A".."Z").to_a.freeze
  CONVERSION_DESCRIPTIONS = {
    to_s: "Turn the value in %{box} into text — for example, the number 123 becomes the text \"123\". Write the result in %{box}.",
    to_i: "Turn the text in %{box} into a whole number — for example, the text \"42\" becomes the number 42. Write the result in %{box}.",
    to_f: "Turn the text in %{box} into a decimal number — for example, the text \"3.14\" becomes the number 3.14. Write the result in %{box}."
  }.freeze

  def initialize(irep, inputs: [])
    @irep = irep
    @inputs = inputs
    @sections = []
    @irep_section_map = {}
    @recipe_cards = []
    @recipe_card_map = {}
    @method_recipe_cards = {}
    @blueprint_initializers = {}
    @class_in_reg = {}
    build_sections(@irep)
    build_recipe_cards
  end

  def generate
    @current_irep = @irep
    @current_section = nil
    @class_in_reg = {}
    parts = []
    parts << "# Task Sheet"
    parts << how_this_works
    parts << workspace_parts
    parts << main_steps
    parts << recipe_cards_section if @recipe_cards.any?
    parts.compact.join("\n\n")
  end

  private

  def build_sections(irep, parent_class: nil)
    child_titles = extract_child_titles(irep)
    irep[:children].each_with_index do |child, idx|
      num = @sections.length + 1
      title = child_titles[idx] || "Section #{num}"
      class_name = title =~ /^Class: (.+)$/ ? $1 : nil
      @sections << { irep: child, number: num, title: title, parent_class: parent_class }
      @irep_section_map[[irep.object_id, idx]] = num
      build_sections(child, parent_class: class_name || parent_class)
    end
  end

  def extract_child_titles(irep)
    titles = {}
    irep[:instructions].each do |inst|
      case inst[:op]
      when "TDEF"
        sym = extract_sym(inst[:args][1])
        idx = parse_irep_index(inst[:args].last)
        titles[idx] = "Method: #{sym}" if idx
      when "SDEF"
        sym = extract_sym(inst[:args][1])
        idx = parse_irep_index(inst[:args].last)
        titles[idx] = "Method: #{sym}" if idx
      when "METHOD"
        idx = parse_irep_index(inst[:args][1])
        if idx && !titles.key?(idx)
          reg = inst[:args][0]
          def_inst = irep[:instructions].find { |i| i[:op] == "DEF" && i[:args][0] == reg }
          sym = def_inst ? extract_sym(def_inst[:args][1]) : nil
          titles[idx] = sym ? "Method: #{sym}" : "Method"
        end
      when "BLOCK"
        idx = parse_irep_index(inst[:args][1])
        titles[idx] = "Block" if idx
      when "LAMBDA"
        idx = parse_irep_index(inst[:args][1])
        titles[idx] = "Lambda" if idx
      when "EXEC"
        idx = parse_irep_index(inst[:args][1])
        unless idx.nil? || titles.key?(idx)
          name = find_class_name_for_exec(irep, inst)
          titles[idx] = name ? "Class: #{name}" : "Class body"
        end
      end
    end
    titles
  end

  def find_class_name_for_exec(irep, exec_inst)
    reg = exec_inst[:args][0]
    irep[:instructions].each do |inst|
      return extract_sym(inst[:args][1]) if %w[CLASS MODULE].include?(inst[:op]) && inst[:args][0] == reg
    end
    nil
  end

  def parse_irep_index(arg)
    return nil unless arg
    arg =~ /^I\[(\d+)\]$/ ? $1.to_i : nil
  end

  def section_for_child(child_index)
    @irep_section_map[[@current_irep.object_id, child_index]]
  end

  def build_recipe_cards
    card_num = 0
    class_body_sections = []

    @sections.each do |section|
      title = section[:title]
      if title.start_with?("Class:") || title.start_with?("Module:") || title == "Class body"
        class_body_sections << section
        next
      end
      card_num += 1
      section[:card_number] = card_num
      @recipe_cards << section
      @recipe_card_map[section[:number]] = card_num

      if title =~ /^Method: (.+)$/
        @method_recipe_cards[$1.to_s] ||= card_num
      end
    end

    class_body_sections.each do |section|
      section[:irep][:instructions].each do |inst|
        next unless inst[:op] == "TDEF"
        sym = extract_sym(inst[:args][1])
        next unless sym == :initialize
        idx = parse_irep_index(inst[:args].last)
        next unless idx
        sec_num = @irep_section_map[[section[:irep].object_id, idx]]
        next unless sec_num && @recipe_card_map[sec_num]
        class_name = section[:title].sub(/^(Class|Module): /, "")
        @blueprint_initializers[class_name] = @recipe_card_map[sec_num]
      end
    end
  end

  def is_blueprint?(name)
    @sections.any? { |s| s[:title] == "Class: #{name}" || s[:title] == "Module: #{name}" }
  end

  def how_this_works
    has_refs = @irep[:pools].any? || @recipe_cards.any? { |c| c[:irep][:pools].any? }
    has_iv = all_irep_instructions.any? { |i| %w[GETIV SETIV].include?(i[:op]) }

    lines = []
    lines << "## How This Works"
    lines << "You're going to follow numbered steps. Each step tells you exactly what to do."
    lines << ""
    lines << "- You have numbered **Boxes** (like mailboxes). Each box holds one value."
    lines << "- There's a **Reference Sheet** with fixed values you can look up." if has_refs
    lines << "- There are **Recipe Cards** at the back — you only use them when a step tells you to." if @recipe_cards.any?
    lines << "- There's an **Output Sheet** where you write down results to show."
    lines << "- Some steps create **Things** — each Thing gets its own **Properties Sheet** where you track its details." if has_iv
    lines << "- The word **nothing** means empty/no value."
    lines.join("\n")
  end

  def all_irep_instructions
    result = @irep[:instructions].dup
    @sections.each { |s| result.concat(s[:irep][:instructions]) }
    result
  end

  def workspace_parts
    parts = []
    parts << boxes_table
    parts << reference_sheet if @current_irep[:pools].any?
    parts << "## Output Sheet\n(Write here when a step tells you to display something)"
    parts << input_section if @inputs.any?
    parts.join("\n\n")
  end

  def boxes_table
    lines = ["## Your Boxes", "| Box | Label | Value |", "|-----|-------|-------|"]
    (1...@current_irep[:nregs]).each do |i|
      label = @current_irep[:local_vars][i] || ""
      lines << "| Box #{i} | #{label} | |"
    end
    lines.join("\n")
  end

  def reference_sheet
    lines = ["## Reference Sheet", "| # | Value |", "|---|-------|"]
    @current_irep[:pools].each_with_index do |val, i|
      lines << "| Ref #{i + 1} | #{display_pool_value(val)} |"
    end
    lines.join("\n")
  end

  def recipe_card_boxes_table
    lines = ["| Box | Label | Value |", "|-----|-------|-------|"]
    (1...@current_irep[:nregs]).each do |i|
      letter = LETTERS[i - 1]
      label = @current_irep[:local_vars][i] || ""
      lines << "| Box #{letter} | #{label} | |"
    end
    lines.join("\n")
  end

  def recipe_card_reference_sheet
    return nil unless @current_irep[:pools].any?
    lines = ["**Reference Sheet for this Recipe Card:**", "| # | Value |", "|---|-------|"]
    @current_irep[:pools].each_with_index do |val, i|
      lines << "| Ref #{i + 1} | #{display_pool_value(val)} |"
    end
    lines.join("\n")
  end

  def input_section
    lines = ["## Input Values", "(Pre-filled input values, used in order when an INPUT step appears)"]
    @inputs.each_with_index do |val, i|
      lines << "#{i + 1}. #{val.inspect}"
    end
    lines.join("\n")
  end

  def main_steps
    steps, addr_to_step = build_steps
    lines = ["## Steps"]

    error_handling_notes(addr_to_step).each do |note|
      lines << ""
      lines << note
    end

    steps.each do |s|
      lines << ""
      if s[:title] && !s[:title].empty?
        lines << "### Step #{s[:num]}: #{s[:title]}"
      else
        lines << "### Step #{s[:num]}"
      end
      lines << s[:body]
    end
    lines.join("\n")
  end

  def recipe_cards_section
    return nil if @recipe_cards.empty?
    parts = ["---\n\n## Recipe Cards"]
    @recipe_cards.each do |card|
      @current_irep = card[:irep]
      @current_section = card
      parts << recipe_card_content(card)
    end
    @current_irep = @irep
    @current_section = nil
    parts.join("\n\n")
  end

  def recipe_card_content(card)
    title = card[:title]

    header = if title =~ /^Method: (.+)$/
      label = card[:parent_class] ? "#{$1} (#{card[:parent_class]})" : $1.to_s
      "### Recipe Card #{card[:card_number]}: #{label}"
    else
      "### Recipe Card #{card[:card_number]}"
    end

    preamble = recipe_card_preamble(card)
    box_tbl = recipe_card_boxes_table
    ref_tbl = recipe_card_reference_sheet

    steps, addr_to_step = build_steps

    step_lines = []
    error_handling_notes(addr_to_step).each do |note|
      step_lines << ""
      step_lines << note
    end

    steps.each do |s|
      step_lines << ""
      if s[:title] && !s[:title].empty?
        step_lines << "#### Step #{s[:num]}: #{s[:title]}"
      else
        step_lines << "#### Step #{s[:num]}"
      end
      step_lines << s[:body]
    end

    result = [header, "", preamble, "", box_tbl]
    result << "" << ref_tbl if ref_tbl
    result << step_lines.join("\n")
    result.join("\n")
  end

  def recipe_card_preamble(card)
    if card[:parent_class]
      "The current Thing is a **#{card[:parent_class]}**."
    else
      "Your starting values are in the boxes below."
    end
  end

  def should_skip?(inst)
    case inst[:op]
    when "CLASS", "MODULE"
      true
    when "EXEC"
      idx = parse_irep_index(inst[:args][1])
      sec = idx ? section_for_child(idx) : nil
      return false unless sec
      sec_title = @sections[sec - 1][:title]
      sec_title.start_with?("Class:") || sec_title.start_with?("Module:") || sec_title == "Class body"
    when "TDEF", "SDEF", "DEF", "METHOD"
      true
    when "BLOCK"
      true
    when "ENTER"
      @current_section != nil
    else
      false
    end
  end

  def build_steps
    all_instructions = @current_irep[:instructions].reject { |i| i[:op] == "NOP" }
    instructions = all_instructions.reject { |i| should_skip?(i) }
    groups = coalesce_interpolations(instructions)

    addr_to_step = {}
    step_num = 0
    groups.each do |group|
      step_num += 1
      if group.is_a?(Array)
        group.each { |inst| addr_to_step[inst[:addr]] = step_num }
      else
        addr_to_step[group[:addr]] = step_num
      end
    end

    all_instructions.each do |inst|
      next if addr_to_step.key?(inst[:addr])
      next_step = nil
      all_instructions.each do |other|
        if other[:addr] > inst[:addr] && addr_to_step.key?(other[:addr])
          next_step = addr_to_step[other[:addr]]
          break
        end
      end
      addr_to_step[inst[:addr]] = next_step if next_step
    end

    @class_in_reg = {} unless @current_section
    steps = []
    step_num = 0
    input_index = 0

    groups.each do |group|
      step_num += 1
      if group.is_a?(Array)
        result = generate_interpolation_step(group)
      else
        result = generate_step(group, addr_to_step, input_index)
        input_index += 1 if result[:consumes_input]
      end
      steps << { num: step_num, title: result[:title], body: result[:body] }
    end

    [steps, addr_to_step]
  end

  def error_handling_notes(addr_to_step)
    return [] if @current_irep[:catch_handlers].empty?

    notes = []
    @current_irep[:catch_handlers].each do |handler|
      begin_step = addr_to_step[handler[:begin]]
      end_step = addr_to_step.select { |addr, _| addr < handler[:end] }.values.max
      target_step = addr_to_step[handler[:target]]
      next unless begin_step && end_step && target_step

      case handler[:type]
      when :rescue
        notes << "**If something goes wrong:** During Steps #{begin_step}-#{end_step}, if an error happens, skip to Step #{target_step}."
      when :ensure
        notes << "**Cleanup:** Steps #{begin_step}-#{end_step} have cleanup. Whether they succeed or fail, the cleanup at Step #{target_step} will always run."
      end
    end
    notes
  end

  def coalesce_interpolations(instructions)
    groups = []
    i = 0
    while i < instructions.length
      group = try_interpolation_group(instructions, i)
      if group
        groups << group
        i += group.length
      else
        groups << instructions[i]
        i += 1
      end
    end
    groups
  end

  def try_interpolation_group(instructions, start)
    inst = instructions[start]
    return nil unless inst[:op] == "STRING"

    base_reg = inst[:args][0]
    base_num = parse_reg(base_reg)
    return nil unless base_num
    next_reg = "R#{base_num + 1}"

    group = [inst]
    i = start + 1

    while i + 1 < instructions.length
      setup = instructions[i]
      strcat = instructions[i + 1]

      break unless strcat[:op] == "STRCAT" && strcat[:args][0] == base_reg
      break unless setup[:args][0] == next_reg
      break unless %w[MOVE STRING].include?(setup[:op])

      group << setup << strcat
      i += 2
    end

    group.length >= 3 ? group : nil
  end

  def generate_interpolation_step(group)
    base_reg = group[0][:args][0]
    initial_pool = pool_index(group[0][:args][1]).to_i
    initial_text = @current_irep[:pools][initial_pool]

    parts = []
    i = 1
    while i < group.length
      setup = group[i]
      if setup[:op] == "MOVE"
        parts << "the value of #{box_name(setup[:args][1])}"
      elsif setup[:op] == "STRING"
        pidx = pool_index(setup[:args][1]).to_i
        text = @current_irep[:pools][pidx]
        parts << "`#{text}`" if text && !text.empty?
      end
      i += 2
    end

    fragments = []
    if initial_text && !initial_text.empty?
      fragments << "start with `#{initial_text}`"
      parts.each { |p| fragments << "add #{p}" }
    elsif parts.any?
      fragments << "take #{parts[0]}"
      parts[1..].each { |p| fragments << "add #{p}" }
    end

    body = "Build the text: #{fragments.join(', then ')}. Write the result in #{box_name(base_reg)}."
    step("Build text", body)
  end

  def box_name(reg_str)
    num = reg_str.sub("R", "").to_i
    return "the current Thing" if num == 0 && @current_section
    return "the program itself" if num == 0

    if @current_section
      letter = LETTERS[num - 1]
      label = @current_irep[:local_vars][num]
      label && !label.empty? ? "Box #{letter} (#{label})" : "Box #{letter}"
    else
      label = @current_irep[:local_vars][num]
      label && !label.empty? ? "Box #{num} (#{label})" : "Box #{num}"
    end
  end

  def ref_label(pidx)
    "Ref #{pidx + 1}"
  end

  def display_pool_value(val)
    val.nil? || val.to_s.empty? ? "(empty text)" : val
  end

  def parse_reg(arg)
    arg =~ /^R(\d+)$/ ? $1.to_i : nil
  end

  def parse_nargs(args)
    args.each { |a| return $1.to_i if a =~ /^n=(\d+)$/ }
    0
  end

  def extract_int(extra_args, comment)
    extra_args.each { |a| return a.to_i if a =~ /^-?\d+$/ }
    return $1.to_i if comment && comment =~ /\(?(-?\d+)\)?/
    0
  end

  def pool_index(arg)
    arg =~ /^L\[(\d+)\]$/ ? $1.to_i : arg
  end

  def resolve_jump_target(args, addr_to_step)
    args.each do |a|
      next if a =~ /^R\d+$/
      next if a =~ /^n=/
      if a =~ /^\d+$/
        target_addr = a.to_i
        return addr_to_step[target_addr] || "?"
      end
    end
    "?"
  end

  def extract_sym(arg)
    return nil unless arg
    arg.sub(/^:/, "").to_sym
  end

  def step(title, body)
    { title: title, body: body, consumes_input: false }
  end

  def generate_step(inst, addr_to_step, input_index)
    op = inst[:op]
    args = inst[:args]

    @class_in_reg[args[0]] = args[1].to_s if op == "GETCONST"

    case op
    when "LOADI_0" then load_int(args[0], 0)
    when "LOADI_1" then load_int(args[0], 1)
    when "LOADI_2" then load_int(args[0], 2)
    when "LOADI_3" then load_int(args[0], 3)
    when "LOADI_4" then load_int(args[0], 4)
    when "LOADI_5" then load_int(args[0], 5)
    when "LOADI_6" then load_int(args[0], 6)
    when "LOADI_7" then load_int(args[0], 7)
    when "LOADI__1" then load_int(args[0], -1)
    when "LOADI8", "LOADI16", "LOADI32"
      load_int(args[0], extract_int(args[1..], inst[:comment]))
    when "LOADINEG"
      load_int(args[0], extract_int(args[1..], inst[:comment]))

    when "LOADNIL"
      step("Clear", "Clear #{box_name(args[0])} (if not empty).")
    when "LOADTRUE"
      step("", "Write **true** in #{box_name(args[0])}.")
    when "LOADFALSE"
      step("", "Write **false** in #{box_name(args[0])}.")
    when "LOADSELF"
      if @current_section
        step("", "Write **the current Thing** in #{box_name(args[0])}.")
      else
        step("", "Write **the program itself** in #{box_name(args[0])}.")
      end
    when "LOADL"
      pidx = pool_index(args[1]).to_i
      step("Look up a value", "Look up **#{ref_label(pidx)}** on the Reference Sheet. Write that value in #{box_name(args[0])}.")
    when "LOADSYM"
      step("", "Write **#{args[1]}** in #{box_name(args[0])}.")
    when "INTERN"
      step("Convert to name", "The value in #{box_name(args[0])} is now a name. Keep it in #{box_name(args[0])}.")
    when "SYMBOL"
      pidx = pool_index(args[1]).to_i
      step("", "Look up **#{ref_label(pidx)}** on the Reference Sheet. Write that name in #{box_name(args[0])}.")

    when "STRING"
      pidx = pool_index(args[1]).to_i
      step("Look up text", "Look up **#{ref_label(pidx)}** on the Reference Sheet. Write a copy of that text in #{box_name(args[0])}.")
    when "STRCAT"
      rnum = parse_reg(args[0])
      r_next = "R#{rnum + 1}"
      step("Combine text", "Take the text in #{box_name(args[0])} and add the text from #{box_name(r_next)} to the end. Keep the result in #{box_name(args[0])}.")

    when "MOVE"
      step("Copy", "Copy the value from #{box_name(args[1])} into #{box_name(args[0])}.")

    when "SSEND"
      handle_ssend(args, inst, input_index)
    when "SSEND0"
      handle_ssend0(args, inst, input_index)
    when "SEND"
      handle_send(args, inst)
    when "SEND0"
      handle_send0(args, inst)
    when "SENDB"
      handle_sendb(args, inst)
    when "SSENDB"
      handle_ssendb(args, inst)

    when "ADD" then arith(args[0], "Add", "and")
    when "SUB" then arith(args[0], "Subtract", "from", reverse: true)
    when "MUL" then arith(args[0], "Multiply", "and")
    when "DIV" then arith(args[0], "Divide", "by")
    when "ADDI"
      n = extract_int(args[1..], inst[:comment])
      step("Add a number", "Add **#{n}** to the value in #{box_name(args[0])}. Write the result back in #{box_name(args[0])}.")
    when "SUBI"
      n = extract_int(args[1..], inst[:comment])
      step("Subtract a number", "Subtract **#{n}** from the value in #{box_name(args[0])}. Write the result back in #{box_name(args[0])}.")
    when "ADDILV"
      n = extract_int(args[2..], inst[:comment])
      step("Add a number", "Add **#{n}** to the value in #{box_name(args[0])}. Write the result back in #{box_name(args[0])}.")
    when "SUBILV"
      n = extract_int(args[2..], inst[:comment])
      step("Subtract a number", "Subtract **#{n}** from the value in #{box_name(args[0])}. Write the result back in #{box_name(args[0])}.")

    when "EQ" then compare(args[0], "equal to")
    when "LT" then compare(args[0], "less than")
    when "LE" then compare(args[0], "less than or equal to")
    when "GT" then compare(args[0], "greater than")
    when "GE" then compare(args[0], "greater than or equal to")

    when "JMP"
      target = resolve_jump_target(args, addr_to_step)
      step("Skip ahead", "Skip ahead to **Step #{target}**.")
    when "JMPIF"
      target = resolve_jump_target(args, addr_to_step)
      step("Check and maybe skip", "Look at #{box_name(args[0])}. If it is **not** 'nothing' and **not** 'false', skip to **Step #{target}**. Otherwise keep going.")
    when "JMPNOT"
      target = resolve_jump_target(args, addr_to_step)
      step("Check and maybe skip", "Look at #{box_name(args[0])}. If it says **nothing** or **false**, skip to **Step #{target}**. Otherwise keep going.")
    when "JMPNIL"
      target = resolve_jump_target(args, addr_to_step)
      step("Check and maybe skip", "Look at #{box_name(args[0])}. If it says **nothing**, skip to **Step #{target}**. Otherwise keep going.")
    when "JMPUW"
      target = resolve_jump_target(args, addr_to_step)
      step("Jump", "Jump to **Step #{target}**.")

    when "RANGE_INC"
      rnum = parse_reg(args[0])
      r_end = "R#{rnum + 1}"
      step("Create range", "Create a range from #{box_name(args[0])} to #{box_name(r_end)} (including the end value). Write it in #{box_name(args[0])}.")
    when "RANGE_EXC"
      rnum = parse_reg(args[0])
      r_end = "R#{rnum + 1}"
      step("Create range", "Create a range from #{box_name(args[0])} to #{box_name(r_end)} (not including the end value). Write it in #{box_name(args[0])}.")

    when "EXCEPT"
      step("Get error", "Something went wrong! Write down the error in #{box_name(args[0])}.")
    when "RESCUE"
      step("Check error type", "Check if the error in #{box_name(args[0])} is the type in #{box_name(args[1])}. Write **true** or **false** in #{box_name(args[1])}.")
    when "RAISEIF"
      step("Re-raise error", "If #{box_name(args[0])} contains an error, raise it (go to the error handler).")
    when "MATCHERR"
      step("", "If #{box_name(args[0])} is **false**, something went wrong — raise an error.")

    when "RETURN"
      return_step(args[0])
    when "RETSELF"
      return_value_step("**the current Thing**")
    when "RETNIL"
      return_value_step("**nothing**")
    when "RETTRUE"
      return_value_step("**true**")
    when "RETFALSE"
      return_value_step("**false**")
    when "BREAK"
      step("Break", "Stop this Recipe Card early. The result is the value in #{box_name(args[0])}.")
    when "RETURN_BLK"
      step("Return from recipe", "Stop everything and go all the way back to where the main recipe was called from. The result is the value in #{box_name(args[0])}.")

    when "STOP"
      step("Done", "**You're done! Stop here.**")

    when "ARRAY"
      handle_array(args, inst)
    when "HASH"
      handle_hash(args, inst)
    when "ARYSPLAT"
      step("", "If the value in #{box_name(args[0])} is not already a list, wrap it in a list. Keep the result in #{box_name(args[0])}.")
    when "ARYPUSH"
      handle_arypush(args, inst)
    when "ARYCAT"
      rnum = parse_reg(args[0])
      src = "R#{rnum + 1}"
      step("Join lists", "Add all items from the list in #{box_name(src)} to the end of the list in #{box_name(args[0])}.")
    when "APOST"
      handle_apost(args)

    when "AREF"
      n = extract_int(args[1..], inst[:comment])
      step("Get list item", "Get item at position **#{n}** from the list in #{box_name(args[0])}. Write it in #{box_name(args[0])}.")
    when "GETIDX0"
      src = args[1].sub(/\[\d+\]$/, "")
      step("Get first item", "Get the first item (position 0) from #{box_name(src)}. Write it in #{box_name(args[0])}.")
    when "GETIDX"
      rnum = parse_reg(args[0])
      r_idx = "R#{rnum + 1}"
      step("Get item by position", "Use the value in #{box_name(r_idx)} as a position. Get that item from #{box_name(args[0])}. Write the result in #{box_name(args[0])}.")
    when "SETIDX"
      rnum = parse_reg(args[0])
      r_idx = "R#{rnum + 1}"
      r_val = "R#{rnum + 2}"
      step("Set item by position", "Use the value in #{box_name(r_idx)} as a position. Set that item in #{box_name(args[0])} to the value in #{box_name(r_val)}.")

    when "GETIV"
      iv_name = args[1].to_s.sub(/^@/, "")
      step("Read property", "Look at the current Thing's Properties Sheet. Find **#{iv_name}** and write its value in #{box_name(args[0])}.")
    when "SETIV"
      iv_name = args[0].to_s.sub(/^@/, "")
      step("Set property", "On the current Thing's Properties Sheet, find the row for **#{iv_name}**. Write the value from #{box_name(args[1])} next to it. (If there's no row for **#{iv_name}**, add one.)")
    when "GETCV"
      cv_name = args[1].to_s.sub(/^@@/, "")
      step("", "Look up the shared value **#{cv_name}** for this blueprint. Write it in #{box_name(args[0])}.")
    when "SETCV"
      cv_name = args[0].to_s.sub(/^@@/, "")
      step("", "Set the shared value **#{cv_name}** for this blueprint to the value in #{box_name(args[1])}.")
    when "GETCONST"
      name = args[1].to_s
      if is_blueprint?(name)
        step("Look up blueprint", "Write **#{name}** in #{box_name(args[0])}. (#{name} is a blueprint for making Things.)")
      else
        step("Look up value", "Look up the value named **#{name}** and write it in #{box_name(args[0])}.")
      end
    when "SETCONST"
      step("", "Save the value in #{box_name(args[1])} under the name **#{args[0]}**.")
    when "GETGV"
      step("", "Look up the shared value **#{args[1]}** and write it in #{box_name(args[0])}.")
    when "SETGV"
      step("", "Save the value in #{box_name(args[1])} as the shared value **#{args[0]}**.")

    when "GETUPVAR"
      levels = args[1].to_i
      pos = args[2].to_i
      scope_desc = levels == 1 ? "the outer Boxes" : "the Boxes #{levels} levels up"
      step("Read outer value", "Go to #{scope_desc}. Read Box #{pos} and write its value in #{box_name(args[0])}.")
    when "SETUPVAR"
      levels = args[1].to_i
      pos = args[2].to_i
      scope_desc = levels == 1 ? "the outer Boxes" : "the Boxes #{levels} levels up"
      step("Write outer value", "Go to #{scope_desc}. Write the value from #{box_name(args[0])} in their Box #{pos}.")

    when "KEY_P"
      sym = extract_sym(args[1])
      step("Check named value", "Check if you were given a value called **#{sym}**. Write **true** or **false** in #{box_name(args[0])}.")
    when "KEYEND"
      step("Verify named values", "Make sure all named values have been used up.")
    when "KARG"
      sym = extract_sym(args[1])
      step("Get named value", "Take the value called **#{sym}** that you were given. Write it in #{box_name(args[0])}.")

    when "LAMBDA"
      idx = parse_irep_index(args[1])
      sec = idx ? section_for_child(idx) : nil
      card = sec ? @recipe_card_map[sec] : nil
      if card
        step("", "Remember that **Recipe Card #{card}** can be used later. Note this in #{box_name(args[0])}.")
      else
        step("", "Prepare a stored set of steps. Note it in #{box_name(args[0])}.")
      end
    when "BLKCALL"
      rnum = parse_reg(args[0])
      nargs = extract_int(args[1..], inst[:comment])
      if nargs > 0
        arg_regs = (1..nargs).map { |i| box_name("R#{rnum + i}") }.join(", ")
        step("", "Follow the steps noted in #{box_name(args[0])} with values #{arg_regs}. Write the result in #{box_name(args[0])}.")
      else
        step("", "Follow the steps noted in #{box_name(args[0])}. Write the result in #{box_name(args[0])}.")
      end
    when "BLKPUSH"
      step("", "Load the extra steps you were given into #{box_name(args[0])}.")

    when "OCLASS"
      step("", "Write **Object** (the base blueprint) in #{box_name(args[0])}.")
    when "TCLASS"
      step("", "Write the current blueprint in #{box_name(args[0])}.")
    when "SCLASS"
      step("", "Get the special version of #{box_name(args[0])}. Write it back in #{box_name(args[0])}.")
    when "SUPER"
      nargs = parse_nargs(args)
      rnum = parse_reg(args[0])
      if nargs > 0
        arg_regs = (1..nargs).map { |i| box_name("R#{rnum + i}") }.join(", ")
        step("", "Do the parent blueprint's version of this recipe with values #{arg_regs}. Write the result in #{box_name(args[0])}.")
      else
        step("", "Do the parent blueprint's version of this recipe. Write the result in #{box_name(args[0])}.")
      end

    when "ALIAS"
      new_name = extract_sym(args[0])
      old_name = args[1].to_s.sub(/^:/, "")
      step("Create alias", "Make **#{new_name}** another name for **#{old_name}**.")
    when "UNDEF"
      sym = extract_sym(args[0])
      step("Remove", "Remove **#{sym}** from the current blueprint.")

    else
      step("Advanced", "Advanced: do **#{op}** with #{args.join(", ")}. (Ask for help if unsure.)")
    end
  end

  def load_int(reg, num)
    step("Write a number", "Write the number **#{num}** in #{box_name(reg)}.")
  end

  def arith(reg, verb, conjunction, reverse: false)
    rnum = parse_reg(reg)
    r_next = "R#{rnum + 1}"
    if reverse
      body = "#{verb} the value in #{box_name(r_next)} from the value in #{box_name(reg)}. Write the result in #{box_name(reg)}."
    else
      body = "#{verb} the value in #{box_name(reg)} #{conjunction} the value in #{box_name(r_next)}. Write the result in #{box_name(reg)}."
    end
    step(verb, body)
  end

  def compare(reg, desc)
    rnum = parse_reg(reg)
    r_next = "R#{rnum + 1}"
    step("Compare", "Compare #{box_name(reg)} and #{box_name(r_next)}. If #{box_name(reg)} is #{desc} #{box_name(r_next)}, write **true** in #{box_name(reg)}. Otherwise write **false**.")
  end

  def handle_ssend(args, inst, input_index)
    reg = args[0]
    sym = extract_sym(args[1])
    nargs = parse_nargs(args)

    if OUTPUT_METHODS.include?(sym) && nargs >= 1
      rnum = parse_reg(reg)
      src = "R#{rnum + 1}"
      output_step(sym, src, reg)
    elsif INPUT_METHODS.include?(sym)
      input_step(reg, input_index)
    else
      generic_call(reg, sym, nargs, on_self: true)
    end
  end

  def handle_ssend0(args, _inst, input_index)
    reg = args[0]
    sym = extract_sym(args[1])

    if INPUT_METHODS.include?(sym)
      input_step(reg, input_index)
    else
      generic_call(reg, sym, 0, on_self: true)
    end
  end

  def handle_send(args, _inst)
    reg = args[0]
    sym = extract_sym(args[1])
    nargs = parse_nargs(args)

    if sym == :new
      handle_new_call(reg, nargs)
    elsif CONVERSION_DESCRIPTIONS.key?(sym)
      step("Convert", CONVERSION_DESCRIPTIONS[sym] % { box: box_name(reg) })
    else
      generic_call(reg, sym, nargs, on_self: false)
    end
  end

  def handle_send0(args, _inst)
    reg = args[0]
    sym = extract_sym(args[1])

    if sym == :new
      handle_new_call(reg, 0)
    elsif CONVERSION_DESCRIPTIONS.key?(sym)
      step("Convert", CONVERSION_DESCRIPTIONS[sym] % { box: box_name(reg) })
    else
      generic_call(reg, sym, 0, on_self: false)
    end
  end

  def handle_sendb(args, _inst)
    reg = args[0]
    sym = extract_sym(args[1])
    nargs = parse_nargs(args)
    rnum = parse_reg(reg)
    block_reg = "R#{rnum + nargs + 1}"

    section = find_block_section(block_reg)
    if ITERATION_METHODS.include?(sym) && section
      return iteration_step(sym, reg, section, nargs, on_self: false)
    end

    card_num = section ? @recipe_card_map[section] : nil

    if nargs > 0
      arg_regs = (1..nargs).map { |i| box_name("R#{rnum + i}") }.join(", ")
      card_ref = card_num ? " using **Recipe Card #{card_num}**" : ""
      step("Do an operation", "Do the **#{sym}** operation on #{box_name(reg)} with values #{arg_regs}#{card_ref}. Write the result in #{box_name(reg)}.")
    else
      card_ref = card_num ? " using **Recipe Card #{card_num}**" : ""
      step("Do an operation", "Do the **#{sym}** operation on #{box_name(reg)}#{card_ref}. Write the result in #{box_name(reg)}.")
    end
  end

  def handle_ssendb(args, _inst)
    reg = args[0]
    sym = extract_sym(args[1])
    nargs = parse_nargs(args)
    rnum = parse_reg(reg)
    block_reg = "R#{rnum + nargs + 1}"

    section = find_block_section(block_reg)
    if ITERATION_METHODS.include?(sym) && section
      return iteration_step(sym, reg, section, nargs, on_self: true)
    end

    card_num = section ? @recipe_card_map[section] : nil

    if nargs > 0
      arg_regs = (1..nargs).map { |i| box_name("R#{rnum + i}") }.join(", ")
      card_ref = card_num ? " using **Recipe Card #{card_num}**" : ""
      step("Do an operation", "Do the **#{sym}** operation with values #{arg_regs}#{card_ref}. Write the result in #{box_name(reg)}.")
    else
      card_ref = card_num ? " using **Recipe Card #{card_num}**" : ""
      step("Do an operation", "Do the **#{sym}** operation#{card_ref}. Write the result in #{box_name(reg)}.")
    end
  end

  def find_block_section(block_reg)
    block_inst = @current_irep[:instructions].reverse.find { |i| i[:op] == "BLOCK" && i[:args][0] == block_reg }
    return nil unless block_inst
    idx = parse_irep_index(block_inst[:args][1])
    idx ? section_for_child(idx) : nil
  end

  def handle_new_call(reg, nargs)
    rnum = parse_reg(reg)
    class_name = @class_in_reg[reg]
    init_card = class_name ? @blueprint_initializers[class_name] : nil

    parts = []
    if class_name
      parts << "Make a new Thing from the **#{class_name}** blueprint."
    else
      parts << "Make a new Thing from the blueprint in #{box_name(reg)}."
    end
    parts << "Number it (Thing #1, Thing #2, etc.) and write its name in #{box_name(reg)}."
    parts << "Start a new **Properties Sheet** for this Thing."

    if init_card
      if nargs > 0
        arg_parts = (1..nargs).map { |i|
          "put the value from #{box_name("R#{rnum + i}")} in the recipe card's Box #{LETTERS[i - 1]}"
        }.join("; ")
        parts << "Then follow **Recipe Card #{init_card}** to set it up — #{arg_parts}. The current Thing is this new Thing."
      else
        parts << "Then follow **Recipe Card #{init_card}** to set it up. The current Thing is this new Thing."
      end
      parts << "When done, come back here and continue with the next step. (Ignore the recipe card's result — the Thing in #{box_name(reg)} is what matters.)"
    end

    step("Make a new Thing", parts.join(" "))
  end

  def output_step(sym, src, target)
    case sym
    when :puts
      step("Display", "Look at #{box_name(src)}. Write that value on a new line on the **Output Sheet**. Then write **nothing** in #{box_name(target)}.")
    when :print
      step("Display", "Look at #{box_name(src)}. Write that value on the **Output Sheet** (no new line). Then write **nothing** in #{box_name(target)}.")
    when :p
      step("Display", "Look at #{box_name(src)}. Write its detailed form on a new line on the **Output Sheet**. Then write the same value in #{box_name(target)}.")
    end
  end

  def input_step(reg, input_index)
    input_val = @inputs[input_index]
    if input_val
      { title: "Input", body: "**INPUT** — Take the next value from the **Input Values** section (#{input_val.inspect}) and write it in #{box_name(reg)}.", consumes_input: true }
    else
      { title: "Input", body: "**INPUT** — Take the next value from the **Input Values** section and write it in #{box_name(reg)}.", consumes_input: true }
    end
  end

  def generic_call(reg, sym, nargs, on_self:)
    rnum = parse_reg(reg)
    card_num = @method_recipe_cards[sym.to_s]

    if card_num
      if nargs > 0
        arg_parts = (1..nargs).map { |i|
          "put the value from #{box_name("R#{rnum + i}")} in the recipe card's Box #{LETTERS[i - 1]}"
        }.join("; ")
        receiver_desc = on_self ? "" : " for the Thing in #{box_name(reg)}"
        step("Follow Recipe Card", "Follow **Recipe Card #{card_num}** (#{sym})#{receiver_desc}. Before you start, #{arg_parts}. When done, come back here and write the result in #{box_name(reg)}.")
      else
        receiver_desc = on_self ? "" : " for the Thing in #{box_name(reg)}"
        step("Follow Recipe Card", "Follow **Recipe Card #{card_num}** (#{sym})#{receiver_desc}. When done, come back here and write the result in #{box_name(reg)}.")
      end
    elsif sym == :+ && nargs == 1
      other = box_name("R#{rnum + 1}")
      step("Combine", "Stick together the value in #{box_name(reg)} and the value in #{other}, in that order. Write the combined result in #{box_name(reg)}.")
    else
      receiver = on_self ? "the current Thing" : "the value in #{box_name(reg)}"
      if nargs > 0
        arg_regs = (1..nargs).map { |i| box_name("R#{rnum + i}") }.join(", ")
        step("Do an operation", "Do the **#{sym}** operation on #{receiver} with values #{arg_regs}. Write the result in #{box_name(reg)}.")
      else
        step("Do an operation", "Do the **#{sym}** operation on #{receiver}. Write the result in #{box_name(reg)}.")
      end
    end
  end

  def return_step(reg)
    if @current_section
      context_return("whatever is in #{box_name(reg)}")
    else
      step("Program done", "The program is done. The result is the value in #{box_name(reg)}.")
    end
  end

  def return_value_step(value)
    if @current_section
      context_return(value)
    else
      step("Program done", "The program is done. The result is #{value}.")
    end
  end

  def context_return(result_desc)
    title = @current_section[:title]
    if title.start_with?("Class:") || title.start_with?("Module:")
      step("", "Done setting up the blueprint.")
    else
      step("Done", "Done with this Recipe Card. **Go back to where you came from.** The result is #{result_desc}.")
    end
  end

  def iteration_step(sym, receiver_reg, section, nargs, on_self:)
    card_num = @recipe_card_map[section]
    receiver_desc = if on_self
      "the current Thing"
    elsif sym == :times
      "the number in #{box_name(receiver_reg)}"
    else
      box_name(receiver_reg)
    end
    result_box = box_name(receiver_reg)

    case sym
    when :each
      step("Repeat for each item",
        "For each item in #{receiver_desc}, follow **Recipe Card #{card_num}** with that item. " \
        "When all items are done, write the original value back in #{result_box}.")
    when :map, :collect
      step("Transform each item",
        "For each item in #{receiver_desc}, follow **Recipe Card #{card_num}** with that item. " \
        "Collect each result into a new list. Write the new list in #{result_box}.")
    when :select, :filter
      step("Keep matching items",
        "For each item in #{receiver_desc}, follow **Recipe Card #{card_num}** with that item. " \
        "Keep only items where the result is **true**. Write the kept items as a new list in #{result_box}.")
    when :reject
      step("Remove matching items",
        "For each item in #{receiver_desc}, follow **Recipe Card #{card_num}** with that item. " \
        "Remove items where the result is **true**. Write the remaining items as a new list in #{result_box}.")
    when :detect, :find
      step("Find one item",
        "For each item in #{receiver_desc}, follow **Recipe Card #{card_num}** with that item. " \
        "Stop at the first item where the result is **true** and write that item in #{result_box}. If no item matches, write **nothing**.")
    when :times
      step("Repeat N times",
        "Repeat **Recipe Card #{card_num}** for each number from **0** up to (but not including) #{receiver_desc}. " \
        "Each time, give the current number as the starting value. When done, write the original number in #{result_box}.")
    when :each_with_index
      step("Repeat with position",
        "For each item in #{receiver_desc}, follow **Recipe Card #{card_num}** with two values: the item and its position (starting from 0). " \
        "When all items are done, write the original value back in #{result_box}.")
    when :each_with_object
      rnum = parse_reg(receiver_reg)
      obj_reg = "R#{rnum + 1}"
      step("Repeat with collector",
        "For each item in #{receiver_desc}, follow **Recipe Card #{card_num}** with two values: the item and the collector in #{box_name(obj_reg)}. " \
        "When all items are done, write the collector in #{result_box}.")
    when :flat_map
      step("Transform and flatten",
        "For each item in #{receiver_desc}, follow **Recipe Card #{card_num}** with that item. " \
        "Collect each result (flattening one level of lists) into a new list. Write the new list in #{result_box}.")
    when :each_slice
      rnum = parse_reg(receiver_reg)
      size_reg = "R#{rnum + 1}"
      step("Repeat in groups",
        "Split #{receiver_desc} into groups of #{box_name(size_reg)} items. For each group, follow **Recipe Card #{card_num}** with that group. " \
        "When done, write the original value back in #{result_box}.")
    when :each_cons
      rnum = parse_reg(receiver_reg)
      size_reg = "R#{rnum + 1}"
      step("Repeat for consecutive groups",
        "Take each consecutive group of #{box_name(size_reg)} items from #{receiver_desc}. For each group, follow **Recipe Card #{card_num}** with that group. " \
        "When done, write the original value back in #{result_box}.")
    else
      step("Repeat",
        "For each item in #{receiver_desc}, follow **Recipe Card #{card_num}** with that item. " \
        "Write the result in #{result_box}.")
    end
  end

  def handle_array(args, inst)
    if args.length >= 3 && args[1] =~ /^R\d+$/
      src = args[1]
      n = args[2].to_i
      if n == 0
        step("Create a list", "Create a new empty list. Write it in #{box_name(args[0])}.")
      else
        src_num = parse_reg(src)
        last = "R#{src_num + n - 1}"
        step("Create a list", "Create a new list from the values in #{box_name(src)} through #{box_name(last)}. Write the list in #{box_name(args[0])}.")
      end
    else
      n = extract_int(args[1..], inst[:comment])
      rnum = parse_reg(args[0])
      if n == 0
        step("Create a list", "Create a new empty list. Write it in #{box_name(args[0])}.")
      else
        last = "R#{rnum + n - 1}"
        step("Create a list", "Create a new list from the values in #{box_name(args[0])} through #{box_name(last)}. Write the list in #{box_name(args[0])}.")
      end
    end
  end

  def handle_hash(args, inst)
    n = extract_int(args[1..], inst[:comment])
    rnum = parse_reg(args[0])
    if n == 0
      step("Create a dictionary", "Create a new empty dictionary. Write it in #{box_name(args[0])}.")
    else
      last = "R#{rnum + n * 2 - 1}"
      step("Create a dictionary", "Create a new dictionary from the pairs in #{box_name(args[0])} through #{box_name(last)}. Write it in #{box_name(args[0])}.")
    end
  end

  def handle_arypush(args, inst)
    rnum = parse_reg(args[0])
    n = extract_int(args[1..], inst[:comment])
    if n == 1
      src = "R#{rnum + 1}"
      step("Add to list", "Add the value in #{box_name(src)} to the end of the list in #{box_name(args[0])}.")
    else
      last = "R#{rnum + n}"
      step("Add to list", "Add the values from #{box_name("R#{rnum + 1}")} through #{box_name(last)} to the end of the list in #{box_name(args[0])}.")
    end
  end

  def handle_apost(args)
    rnum = parse_reg(args[0])
    pre = args[1].to_i
    post = args[2].to_i
    if post == 0
      if pre == 0
        step("Unpack list", "Take all items from the list in #{box_name(args[0])} and keep them as a new list in #{box_name(args[0])}.")
      else
        step("Unpack list", "Skip the first **#{pre}** item#{'s' if pre != 1} in the list in #{box_name(args[0])}. Keep the remaining items as a new list in #{box_name(args[0])}.")
      end
    else
      post_regs = (1..post).map { |i| box_name("R#{rnum + i}") }.join(", ")
      if pre == 0
        step("Unpack list", "From the list in #{box_name(args[0])}: take the last **#{post}** item#{'s' if post != 1} and put in #{post_regs}. Keep the rest as a new list in #{box_name(args[0])}.")
      else
        step("Unpack list", "From the list in #{box_name(args[0])}: skip the first **#{pre}** item#{'s' if pre != 1}, take the last **#{post}** item#{'s' if post != 1} and put in #{post_regs}. Keep the remaining items as a new list in #{box_name(args[0])}.")
      end
    end
  end
end
