require "human_ruby/extensions"

HumanRuby::Extensions.register(
  receiver: "File", method: :read, arity: 1, returns: :string
) do |args|
  File.read(args[0])
end
