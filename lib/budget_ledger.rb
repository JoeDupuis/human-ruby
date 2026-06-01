module HumanRuby
  class BudgetLedger
    class Aborted < StandardError; end

    attr_reader :hits, :spent

    def initialize(max_hits: nil, max_spend: nil, prompt: nil, out: $stderr)
      @max_hits = max_hits
      @max_spend = max_spend
      @prompt = prompt
      @out = out
      @hits = 0
      @spent = 0.0
    end

    def affordable?(cost: 0.0)
      within_hit_ceiling?(@hits + 1) && within_spend_ceiling?(@spent + cost.to_f)
    end

    def authorize(cost: 0.0)
      return true if affordable?(cost: cost)

      ask_operator(@hits + 1, @spent + cost.to_f)
    end

    def charge(cost: 0.0)
      @hits += 1
      @spent += cost.to_f
      @hits
    end

    private

    def within_hit_ceiling?(count)
      @max_hits.nil? || count <= @max_hits
    end

    def within_spend_ceiling?(amount)
      @max_spend.nil? || amount <= @max_spend
    end

    def ask_operator(next_hits, next_spend)
      raise Aborted, "budget ceiling reached and no operator prompt was provided" if @prompt.nil?

      announce(next_hits, next_spend)
      loop do
        answer = @prompt.call.to_s.strip.downcase
        case answer
        when "c", "continue", "y", "yes" then return true
        when "a", "abort", "n", "no" then raise Aborted, "operator aborted at the budget ceiling"
        end
      end
    end

    def announce(next_hits, next_spend)
      parts = []
      parts << "#{next_hits} HITs (ceiling #{@max_hits})" if @max_hits
      parts << format("$%.2f (ceiling $%.2f)", next_spend, @max_spend) if @max_spend
      @out.puts "human-ruby: budget ceiling reached — the next post would bring the run to #{parts.join(' and ')}."
      @out.puts "human-ruby: continue spending? [c (continue) / a (abort)]"
    end
  end
end
