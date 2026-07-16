class PremadeProgram
  Record = Data.define(:key, :name, :blurb, :steps, :source)

  class << self
    def all
      @all ||= YAML.load_file(Rails.root.join("config", "premade_programs.yml")).map do |entry|
        Record.new(**entry.symbolize_keys)
      end
    end

    def find(key)
      all.find { |program| program.key == key }
    end
  end
end
