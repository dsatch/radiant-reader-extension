require "ostruct"

module RadiantReader
  # The account pages' regions, from the old lib/reader_admin_ui.rb, so a
  # site or another extension can add its own partials to them, as Radiant's
  # admin pages allow: Radiant::AdminUI.instance.account.edit.add(:form,
  # "my_fields"). Partials named with a folder are found from the view
  # paths' root, so the engine's own are given in full.
  #
  # The Gravatar partials are gone from edit, new and edit_profile, as Dean
  # decided (19 Dec 2026); the profile form has a field for readers' own
  # photos instead.
  # Changing the email address or password now needs the current password,
  # also as Dean decided, so the account form has a field for it.
  module Regions
    def self.account
      OpenStruct.new.tap do |account|
        account.dashboard = Radiant::AdminUI::RegionSet.new do |dashboard|
          dashboard.main.concat %w[radiant_reader/dashboard/welcome radiant_reader/dashboard/groups]
          dashboard.sidebar.concat %w[radiant_reader/dashboard/profile radiant_reader/dashboard/messages]
        end
        account.index = Radiant::AdminUI::RegionSet.new do |index|
          index.main.concat %w[radiant_reader/readers/directory]
        end
        account.show = Radiant::AdminUI::RegionSet.new do |show|
          show.main.concat %w[radiant_reader/readers/memberships radiant_reader/readers/description]
          show.sidebar.concat %w[radiant_reader/readers/profile]
        end
        account.edit = Radiant::AdminUI::RegionSet.new do |edit|
          edit.main.concat %w[preamble form]
          edit.form.concat %w[edit_name edit_email edit_password edit_current_password buttons]
        end
        account.edit_profile = Radiant::AdminUI::RegionSet.new do |edit_profile|
          edit_profile.main.concat %w[preamble profile_form]
          edit_profile.profile_form.concat %w[edit_honorific edit_name edit_photo edit_dob edit_phone edit_mobile edit_address
                                              edit_shareability buttons]
        end
        account.new = account.edit
      end
    end

    # Adds the account regions to Radiant's admin UI, once.
    def self.install(admin = ::Radiant::AdminUI.instance)
      unless admin.respond_to?(:account)
        ::Radiant::AdminUI.class_eval do
          attr_accessor :account
          alias_method :accounts, :account
        end
      end
      admin.account ||= account
    end
  end
end
