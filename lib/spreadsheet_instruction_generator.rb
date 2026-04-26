require_relative "instruction_generator"

class SpreadsheetInstructionGenerator < InstructionGenerator
  def generate_data
    @current_irep = @irep
    @current_section = nil
    @class_in_reg = {}
    @thing_counter = 0

    main_steps, main_addr_to_step = build_steps
    main_steps = post_process_steps(main_steps)
    main_steps_data = main_steps.map { |s| { num: s[:num], title: s[:title], body: s[:body], opcodes: s[:opcodes] || [] } }

    main_boxes = filter_used_boxes(boxes_data, main_steps, /Box (\d+)/, :number)

    recipe_cards_data = build_recipe_cards_data
    return_map = find_return_steps(main_steps_data, recipe_cards_data)
    recipe_cards_data.each { |card| card[:return_to_step] = return_map[card[:number]] }

    data = {
      main: {
        boxes: main_boxes,
        references: references_data(@irep),
        steps: main_steps_data,
        inputs: @inputs,
        error_notes: error_handling_notes(main_addr_to_step)
      },
      recipe_cards: recipe_cards_data,
      has_things: all_irep_instructions.any? { |i| %w[GETIV SETIV].include?(i[:op]) }
    }

    @current_irep = @irep
    @current_section = nil
    data
  end

  private

  def display_pool_value(val)
    val.nil? || val.to_s.empty? ? "" : val
  end

  def boxes_data
    (1...@irep[:nregs]).map do |i|
      label = @irep[:local_vars][i] || ""
      { number: i, label: label }
    end
  end

  def references_data(irep)
    irep[:pools].each_with_index.map do |val, i|
      { number: i + 1, value: display_pool_value(val) }
    end
  end

  def recipe_boxes_data
    (1...@current_irep[:nregs]).map do |i|
      letter = LETTERS[i - 1]
      label = @current_irep[:local_vars][i] || ""
      { letter: letter, label: label }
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
        opcodes = group.map { |i| inst_signature(i) }
      else
        result = generate_step(group, addr_to_step, input_index)
        input_index += 1 if result[:consumes_input]
        opcodes = [inst_signature(group)]
      end
      steps << { num: step_num, title: result[:title], body: result[:body], meta: result[:meta], opcodes: opcodes }
    end

    [steps, addr_to_step]
  end

  def inst_signature(inst)
    parts = [inst[:op]]
    parts.concat(inst[:args]) if inst[:args] && !inst[:args].empty?
    parts.join(" ")
  end

  def filter_used_boxes(boxes, steps, pattern, key)
    used = []
    steps.each { |s| s[:body].to_s.scan(pattern).flatten.each { |m| used << m unless used.include?(m) } }
    boxes.select { |b| used.include?(b[key].to_s) }
  end

  def build_recipe_cards_data
    @recipe_cards.map do |card|
      @current_irep = card[:irep]
      @current_section = card

      steps, addr_to_step = build_steps
      steps = post_process_steps(steps)

      title = card[:title]
      display_title = if title =~ /^Method: (.+)$/
        card[:parent_class] ? "#{$1} (#{card[:parent_class]})" : $1.to_s
      else
        "Recipe Card #{card[:card_number]}"
      end

      filtered_boxes = filter_used_boxes(recipe_boxes_data, steps, /Box ([A-Z])/, :letter)

      {
        number: card[:card_number],
        title: display_title,
        raw_title: card[:title],
        parent_class: card[:parent_class],
        boxes: filtered_boxes,
        references: references_data(card[:irep]),
        steps: steps.map { |s| { num: s[:num], title: s[:title], body: s[:body], opcodes: s[:opcodes] || [] } },
        error_notes: error_handling_notes(addr_to_step)
      }
    end
  end

  def find_return_steps(main_steps, recipe_cards_data)
    return_map = {}
    recipe_cards_data.each do |card|
      main_steps.each_with_index do |s, idx|
        if s[:body].to_s =~ /Recipe Card #{card[:number]}[\s']/
          next_step = main_steps[idx + 1]
          return_map[card[:number]] = next_step ? next_step[:num] : nil
          break
        end
      end
    end
    return_map
  end

  def post_process_steps(steps)
    result = []
    i = 0
    while i < steps.length
      s = steps[i]
      if s[:title] == "Look up blueprint" && i + 1 < steps.length && steps[i + 1][:title] == "Make a new Thing"
        combined_opcodes = (s[:opcodes] || []) + (steps[i + 1][:opcodes] || [])
        merged = merge_new_thing_steps(s, steps[i + 1])
        merged.each { |m| m[:opcodes] = combined_opcodes }
        result.concat(merged)
        i += 2
      else
        result << s
        i += 1
      end
    end
    renumber_steps(result)
  end

  def merge_new_thing_steps(_getconst_step, new_step)
    meta = new_step[:meta] || {}
    class_name = meta[:class_name]
    init_card = meta[:init_card]
    reg = meta[:reg]
    nargs = meta[:nargs] || 0
    rnum = meta[:rnum] || 0

    if @current_section
      thing_desc = class_name ? "a new #{class_name} Thing" : "a new Thing"
      thing_label = "the new Thing's name"
    else
      @thing_counter += 1
      thing_name = class_name ? "Thing ##{@thing_counter} (#{class_name})" : "Thing ##{@thing_counter}"
      thing_label = "'#{thing_name}'"
    end

    steps = []

    if @current_section
      body1 = "Create #{thing_desc}. Give it the next Thing number and write its name in #{box_name(reg)}. On the 'Things & Properties' tab, start a section for it."
    else
      body1 = "Write #{thing_label} in #{box_name(reg)}. On the 'Things & Properties' tab, start a section for #{thing_name}."
    end
    steps << { num: 0, title: "", body: body1 }

    if init_card
      parts = ["Go to the 'Recipe Card #{init_card}' tab."]
      parts << "Write #{thing_label} in the THIS THING cell at the top — that tells the recipe which Thing to work on."
      if nargs > 0
        arg_parts = (1..nargs).map { |i|
          "put the value from #{box_name("R#{rnum + i}")} in Box #{LETTERS[i - 1]}"
        }.join("; ")
        parts << "Before starting, #{arg_parts}."
      end
      parts << "Follow the steps there, then come back here."
      steps << { num: 0, title: "", body: parts.join(" ") }
    end

    steps
  end

  def renumber_steps(steps)
    num = 0
    steps.map do |s|
      if s[:num].is_a?(String) && s[:num] =~ /^(\d+)[a-z]$/
        num = $1.to_i if $1.to_i > num
        s
      else
        num += 1
        s.merge(num: num)
      end
    end
  end

  def generate_step(inst, addr_to_step, input_index)
    op = inst[:op]
    args = inst[:args]

    @class_in_reg[args[0]] = args[1].to_s if op == "GETCONST"

    case op
    when "GETCONST"
      name = args[1].to_s
      if is_blueprint?(name)
        s = step("Look up blueprint", "")
        s[:meta] = { class_name: name, reg: args[0] }
        s
      else
        step("Look up value", "Look up the value named #{name} and write it in #{box_name(args[0])}.")
      end
    when "GETIV"
      iv_name = args[1].to_s.sub(/^@/, "")
      step("Read property", "Go to the 'Things & Properties' tab. Find this Thing's section. Find the row whose Property is `#{iv_name}`, and write its Value in #{box_name(args[0])}.")
    when "SETIV"
      iv_name = args[0].to_s.sub(/^@/, "")
      step("Set property", "Go to the 'Things & Properties' tab. Find this Thing's section. Add a row: write `#{iv_name}` in the Property column and the value from #{box_name(args[1])} in the Value column. (If a row for `#{iv_name}` already exists, just overwrite its Value.)")
    when "JMPNOT"
      target = resolve_jump_target(args, addr_to_step)
      step("Check and maybe skip", "Look at #{box_name(args[0])}. If it's empty or says false, skip to Step #{target}. Otherwise keep going.")
    when "JMPIF"
      target = resolve_jump_target(args, addr_to_step)
      step("Check and maybe skip", "Look at #{box_name(args[0])}. If it has a value (not empty, not false), skip to Step #{target}. Otherwise keep going.")
    when "JMPNIL"
      target = resolve_jump_target(args, addr_to_step)
      step("Check and maybe skip", "Look at #{box_name(args[0])}. If it's empty, skip to Step #{target}. Otherwise keep going.")
    when "STOP"
      step("Done", "You're done! Stop here.")
    when "RETNIL"
      if @current_section
        title = @current_section[:title]
        if title.start_with?("Class:") || title.start_with?("Module:")
          step("", "Done setting up the blueprint.")
        else
          step("Done", "Leave the RESULT cell empty. Then go back to the Main tab.")
        end
      else
        step("Program done", "The program is done.")
      end
    else
      super
    end
  end

  def handle_new_call(reg, nargs)
    rnum = parse_reg(reg)
    class_name = @class_in_reg[reg]
    init_card = class_name ? @blueprint_initializers[class_name] : nil

    s = step("Make a new Thing", "")
    s[:meta] = {
      class_name: class_name,
      init_card: init_card,
      reg: reg,
      nargs: nargs,
      rnum: rnum
    }
    s
  end

  def handle_send(args, _inst)
    reg = args[0]
    sym = extract_sym(args[1])
    nargs = parse_nargs(args)

    if sym == :new
      handle_new_call(reg, nargs)
    elsif sym == :to_s
      step("Convert", "#{box_name(reg)} now contains the text version of its value.")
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
    elsif sym == :to_s
      step("Convert", "#{box_name(reg)} now contains the text version of its value.")
    elsif CONVERSION_DESCRIPTIONS.key?(sym)
      step("Convert", CONVERSION_DESCRIPTIONS[sym] % { box: box_name(reg) })
    else
      generic_call(reg, sym, 0, on_self: false)
    end
  end

  def output_step(sym, src, target)
    case sym
    when :puts
      step("Display", "Look at #{box_name(src)}. Write that value on a new line in the OUTPUT area on the Main tab. Then clear #{box_name(target)}.")
    when :print
      step("Display", "Look at #{box_name(src)}. Write that value in the OUTPUT area on the Main tab (no new line). Then clear #{box_name(target)}.")
    when :p
      step("Display", "Look at #{box_name(src)}. Write its detailed form on a new line in the OUTPUT area on the Main tab. Then write the same value in #{box_name(target)}.")
    end
  end

  def context_return(result_desc)
    title = @current_section[:title]
    if title.start_with?("Class:") || title.start_with?("Module:")
      step("", "Done setting up the blueprint.")
    else
      step("Done", "Write #{result_desc} in the RESULT cell below. Then go back to the Main tab.")
    end
  end

  def generic_call(reg, sym, nargs, on_self:)
    rnum = parse_reg(reg)
    card_num = @method_recipe_cards[sym.to_s]

    if card_num
      if nargs > 0
        arg_parts = (1..nargs).map { |i|
          "put the value from #{box_name("R#{rnum + i}")} in Box #{LETTERS[i - 1]}"
        }.join("; ")
        receiver_desc = on_self ? "" : " for the Thing in #{box_name(reg)}"
        step("Follow Recipe Card", "Go to the 'Recipe Card #{card_num}' tab (#{sym})#{receiver_desc}. Before you start, #{arg_parts}. When done, copy the RESULT from that tab into #{box_name(reg)}.")
      else
        receiver_desc = on_self ? "" : " for the Thing in #{box_name(reg)}"
        step("Follow Recipe Card", "Go to the 'Recipe Card #{card_num}' tab (#{sym})#{receiver_desc}. When done, copy the RESULT from that tab into #{box_name(reg)}.")
      end
    elsif sym == :+ && nargs == 1
      other = box_name("R#{rnum + 1}")
      step("Combine", "Stick together the value in #{box_name(reg)} and the value in #{other}, in that order. Write the combined result in #{box_name(reg)}.")
    else
      receiver = on_self ? "this Thing" : "the value in #{box_name(reg)}"
      if nargs > 0
        arg_regs = (1..nargs).map { |i| box_name("R#{rnum + i}") }.join(", ")
        step("Do an operation", "Do the #{sym} operation on #{receiver} with values #{arg_regs}. Write the result in #{box_name(reg)}.")
      else
        step("Do an operation", "Do the #{sym} operation on #{receiver}. Write the result in #{box_name(reg)}.")
      end
    end
  end

  def step(title, body)
    body = body.gsub("**", "")
    body = body.gsub(/[Ww]rite nothing in /) { |m| m[0] == "W" ? "Clear " : "clear " }
    body = body.gsub(/[Ww]rite nothing/) { |m| m[0] == "W" ? "Leave it empty" : "leave it empty" }
    { title: title, body: body, consumes_input: false }
  end

  def load_int(reg, num)
    step("Write a number", "Write the number #{num} in #{box_name(reg)}.")
  end

  def input_step(reg, input_index)
    input_val = @inputs[input_index]
    if input_val
      { title: "Input", body: "INPUT \u2014 Take the next value from the Input Values section (#{input_val.inspect}) and write it in #{box_name(reg)}.", consumes_input: true }
    else
      { title: "Input", body: "INPUT \u2014 Take the next value from the Input Values section and write it in #{box_name(reg)}.", consumes_input: true }
    end
  end
end
