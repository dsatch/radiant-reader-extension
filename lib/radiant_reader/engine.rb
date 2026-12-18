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

    # Where the reader reaches into Radiant's own classes. Every such use is
    # listed here, so a change in Radiant (such as #467's namespacing) is
    # found in one place:
    # - User gains a reader account (RadiantReader::UserLink).
    # - Group, Permission and Reader link to ::User, ::Page and Radiant's
    #   UserActionStamps and Radiant::Config.
    # - The reader's Radius tags are added to ::Page, as Radiant's extension
    #   docs describe. MessagePage is a ::Page, rendered with ::Layout.
    #   Outside email, its r:site calls Radiant's own (TagEnvironment#radiant_tag).
    config.to_prepare do
      ::User.include(RadiantReader::UserLink) unless ::User < RadiantReader::UserLink
      RadiantReader::Tags.define_on_page(::Page) { |page| RadiantReader::TagEnvironment.new(page) }
    end
  end
end
