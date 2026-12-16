require "radiant_reader/version"
require "radiant_reader/postal_address"
require "radiant_reader/accounts"
require "radiant_reader/groups"
require "radiant_reader/permissions"
require "radiant_reader/messages"
require "radiant_reader/tags"

# The reader extension's rules, ported to plain Ruby for Rails 8, part by
# part. The old Radiant extension stays in app/ and lib/ until the port is
# done, as the source the tests compare against.
module RadiantReader
end
