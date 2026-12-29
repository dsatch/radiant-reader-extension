source "https://rubygems.org"

gemspec name: "radiant_reader"

# Radiant on Rails 8, from its rails8 branch.
# Radiant isn't on rubygems.org as a Rails 8 gem yet. To use a local
# checkout instead: bundle config set --local local.radiant ../radiant
gem "radiant", github: "radiant/radiant", branch: "rails8"
gem "radiant_layouts", github: "dsatch/radiant-share-layouts-extension", branch: "rails8"
gem "sqlite3", ">= 2.1"
gem "trilogy" # to test on MySQL

gem "minitest", "~> 5.25"
gem "rake"

# Radiant renders tags with Radius; the tests use it to render the old
# and new tags side by side.
gem "radius", "~> 0.7"

# Renders the old Haml views side by side in the tests.
gem "haml", "~> 6.3", require: false
