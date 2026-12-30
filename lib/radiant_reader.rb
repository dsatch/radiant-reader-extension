require "radiant_reader/version"
require "radiant_reader/postal_address"
require "radiant_reader/accounts"
require "radiant_reader/passwords"
require "radiant_reader/groups"
require "radiant_reader/permissions"
require "radiant_reader/messages"
require "radiant_reader/tag_help"
require "radiant_reader/tags"
require "radiant_reader/message_tag_reference"
require "radiant_reader/reader_error"

# The reader extension's rules, ported to plain Ruby for Rails 8, part by
# part, and the Rails engine that uses them inside Radiant. The old Radiant
# extension stays in legacy/ until the port is done, as the source the
# tests compare against.
module RadiantReader
  # The reader's tables keep their old names (readers, groups, ...), so
  # existing sites keep their data. Defined before the engine's
  # isolate_namespace, which would otherwise prefix them radiant_reader_.
  def self.table_name_prefix = ""
end

# The engine only loads inside a Rails app (Radiant); the rules above work
# without Rails.
if defined?(Rails::Engine)
  require "sanitize"
  require "radiant_reader/generous"
  require "image_processing/vips"
  require "radiant_reader/regions"
  require "radiant_reader/settings"
  require "radiant_reader/internet_address"
  require "radiant_reader/registration_limits"
  require "radiant_reader/admin_routes"
  require "radiant_reader/engine"
end
