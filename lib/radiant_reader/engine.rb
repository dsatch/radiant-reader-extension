# Radiant loads this itself before the gems; required here too so the
# gem can load on its own.
require "radiant/extension"

module RadiantReader
  # The reader extension as a Radiant extension (Rails engine). Its models,
  # controllers and routes live under RadiantReader, so they can't clash
  # with Radiant's or another extension's.
  class Engine < Rails::Engine
    include Radiant::Extension
    isolate_namespace RadiantReader

    extension_name "Reader"
    description    "Site visitors who sign in: reader accounts, groups, " \
                   "group-only pages and messages to readers."
    version        RadiantReader::VERSION
    url            "https://github.com/dsatch/radiant-reader-extension"
  end
end
