module Opcodes
  module SendPrimitives
    PRIMITIVES = {
      "puts" => :render_puts,
      "print" => :render_print,
      "p" => :render_p,
      "to_s" => :render_to_s,
      "to_i" => :render_to_i,
      "to_f" => :render_to_f,
      "new" => :render_new,
      "length" => :render_length,
      "size" => :render_length,
      "[]" => :render_aref,
      "[]=" => :render_aset,
      "<<" => :render_push
    }.freeze

    ITERATION_PRIMITIVES = {
      "each" => :render_each,
      "map" => :render_map,
      "collect" => :render_map,
      "select" => :render_select,
      "filter" => :render_select,
      "reject" => :render_reject,
      "times" => :render_times,
      "find" => :render_find,
      "detect" => :render_find
    }.freeze

    def primitive_phrase(sym, dest:, receiver_phrase:, arity:, with_block: false)
      key = sym.to_s.sub(/^:/, "")
      table = with_block ? ITERATION_PRIMITIVES : PRIMITIVES
      name = table[key]
      return nil unless name
      __send__(name, dest: dest, receiver_phrase: receiver_phrase, arity: arity)
    end

    private

    def render_puts(dest:, arity:, **)
      n, _ = arity
      case n
      when :splat
        "Write each value from the splatted array (in #{reg_at(dest, 1)}) to OUTPUT, each on its own line. Then clear #{dest}."
      when 0
        "Write a blank line to OUTPUT. Then clear #{dest}."
      when 1
        "Write the value in #{reg_at(dest, 1)} to OUTPUT on its own line. Then clear #{dest}."
      else
        "Write the values in #{reg_at(dest, 1)}..#{reg_at(dest, n)} to OUTPUT, each on its own line. Then clear #{dest}."
      end
    end

    def render_print(dest:, arity:, **)
      n, _ = arity
      case n
      when :splat
        "Write each value from the splatted array (in #{reg_at(dest, 1)}) to OUTPUT back-to-back (no newlines added). Then clear #{dest}."
      when 0
        "Do nothing. Then clear #{dest}."
      when 1
        "Write the value in #{reg_at(dest, 1)} to OUTPUT (no newline added). Then clear #{dest}."
      else
        "Write the values in #{reg_at(dest, 1)}..#{reg_at(dest, n)} to OUTPUT back-to-back (no newlines added). Then clear #{dest}."
      end
    end

    def render_p(dest:, arity:, **)
      n, _ = arity
      case n
      when :splat
        "Write the inspect-form of each value from the splatted array (in #{reg_at(dest, 1)}) to OUTPUT, each on its own line. Put the splatted array in #{dest}."
      when 0
        "Do nothing. Then clear #{dest}."
      when 1
        "Write the inspect-form of the value in #{reg_at(dest, 1)} to OUTPUT on its own line. Then copy that value into #{dest}."
      else
        "Write the inspect-form of each value in #{reg_at(dest, 1)}..#{reg_at(dest, n)} to OUTPUT, each on its own line. Then put those values as an array in #{dest}."
      end
    end

    def render_to_s(dest:, receiver_phrase:, **)
      "Turn #{receiver_phrase} into text. Example: the number `123` becomes the text `\"123\"`. Put the result in #{dest}."
    end

    def render_to_i(dest:, receiver_phrase:, **)
      "Turn #{receiver_phrase} into a whole number. Example: the text `\"42\"` becomes the number `42`. Put the result in #{dest}."
    end

    def render_to_f(dest:, receiver_phrase:, **)
      "Turn #{receiver_phrase} into a decimal number. Example: the text `\"3.14\"` becomes the number `3.14`. Put the result in #{dest}."
    end

    def render_new(dest:, receiver_phrase:, arity:, **)
      n, _ = arity
      arg_clause =
        case n
        when :splat then " Pass the splatted array in #{reg_at(dest, 1)} as the args."
        when 0 then ""
        when 1 then " Pass the value in #{reg_at(dest, 1)} as the arg."
        else " Pass the values in #{reg_at(dest, 1)}..#{reg_at(dest, n)} as the args."
        end
      "Make a new instance of the class held in #{receiver_phrase}.#{arg_clause} Run its `initialize` recipe on the new instance, then put the new instance in #{dest}."
    end

    def render_length(dest:, receiver_phrase:, **)
      "Count the items in #{receiver_phrase} (characters for a String, elements for an Array, key/value pairs for a Hash). Put the count in #{dest}."
    end

    def render_aref(dest:, receiver_phrase:, arity:, **)
      n, _ = arity
      case n
      when 1
        "Look up index/key #{reg_at(dest, 1)} in #{receiver_phrase}. Put the value in #{dest}."
      else
        "Look up #{receiver_phrase} using the args in #{reg_at(dest, 1)}..#{reg_at(dest, n)}. Put the value in #{dest}."
      end
    end

    def render_aset(dest:, receiver_phrase:, arity:, **)
      n, _ = arity
      if n == 2
        "In #{receiver_phrase}, set index/key #{reg_at(dest, 1)} to the value in #{reg_at(dest, 2)}. Then put #{reg_at(dest, 2)} in #{dest}."
      else
        "In #{receiver_phrase}, perform an indexed assignment using the args in #{reg_at(dest, 1)}..#{reg_at(dest, n)}. Then put the assigned value in #{dest}."
      end
    end

    def render_push(dest:, receiver_phrase:, arity:, **)
      _, _ = arity
      "Append the value in #{reg_at(dest, 1)} to #{receiver_phrase} (push for Array, concat for String). #{dest} still holds the (now-extended) collection."
    end

    def render_each(dest:, receiver_phrase:, **)
      "For each item in #{receiver_phrase}, run the block with that item. When all items are done, put the original collection back in #{dest}."
    end

    def render_map(dest:, receiver_phrase:, **)
      "For each item in #{receiver_phrase}, run the block with that item. Collect every block result into a new array. Put the new array in #{dest}."
    end

    def render_select(dest:, receiver_phrase:, **)
      "For each item in #{receiver_phrase}, run the block with that item. Keep only the items where the block result is truthy. Put the kept items as a new array in #{dest}."
    end

    def render_reject(dest:, receiver_phrase:, **)
      "For each item in #{receiver_phrase}, run the block with that item. Drop the items where the block result is truthy. Put the remaining items as a new array in #{dest}."
    end

    def render_times(dest:, receiver_phrase:, **)
      "For each whole number from `0` up to (but not including) #{receiver_phrase}, run the block with that number. When done, put the original number back in #{dest}."
    end

    def render_find(dest:, receiver_phrase:, **)
      "For each item in #{receiver_phrase}, run the block with that item. Stop at the first item whose block result is truthy and put that item in #{dest}. If no item matches, put nil in #{dest}."
    end
  end
end
