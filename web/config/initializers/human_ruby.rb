lib = File.expand_path("../../../lib", __dir__)
$LOAD_PATH.unshift(lib) unless $LOAD_PATH.include?(lib)

require "platform"
require "segment_runner"
require "sheet_store"
require "step_counter"
require "trace_store"
require "human_ruby/extensions"
require "human_ruby/graph_client"

Dir[File.join(lib, "extensions", "*.rb")].sort.each { |f| require f }
