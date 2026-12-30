module RadiantReader
  # The reader's settings, as the old config/initializers/radiant_config.rb
  # defined them: unchanged, with their defaults. New (Dean, 26 Dec 2026):
  # reader.show_nicknames?, whether the forms ask for a nickname, and
  # reader.default_country, the country a blank address form starts with,
  # and reader.registration_words, an organisation's own words above the
  # registration form. reader.registration_seconds and
  # reader.registrations_per_hour are its spam filter (RegistrationLimits,
  # 27 Dec 2026). reader.unpublish_private_pages? is what happens to a page
  # when its only group is deleted (GroupRemoval, 28 Dec 2026), and
  # reader.sign_in_codes? is signing in with an emailed code (30 Dec 2026).
  #
  # Radiant 1's define stored each default in the database whenever the
  # site started, if it wasn't there. Radiant 8 registers its own settings'
  # definitions at start-up (for the Settings screen's checkboxes and
  # menus) and stores their defaults once, since the database may not exist
  # when the site starts. As Dean decided (19 Dec 2026), the reader does the
  # same: register adds the definitions, and a migration stores each
  # default a site doesn't have yet (store_defaults).
  module Settings
    LAYOUTS = -> { ::Layout.all.map(&:name) }

    DEFINITIONS = {
      "reader.allow_registration?" => { default: true },
      "reader.require_confirmation?" => { default: true },
      "reader.layout" => { select_from: LAYOUTS, allow_blank: false },
      "reader.registration_words" => { allow_blank: true },
      "reader.registration_seconds" => { type: :integer, default: 3, units: "seconds" },
      "reader.registrations_per_hour" => { type: :integer, default: 20 },
      "reader.sign_in_codes?" => { default: true },
      "reader.get_profile?" => { default: true },
      "reader.public?" => { default: false },
      "reader.directory_visibility" => { select_from: %w[public private grouped none], allow_blank: false, default: "private" },
      "reader.share_details?" => { default: false },
      "reader.profiles_path" => { default: "directory" },
      "reader.preferences_path" => { default: "account" },
      "reader.login_to" => { default: "dashboard" },
      "reader.show_honorifics?" => { default: false },
      "reader.show_nicknames?" => { default: false },
      "reader.default_country" => { select_from: PostalAddress::COUNTRIES, allow_blank: true },
      "reader.show_descriptions?" => { default: false },
      "reader.show_dobs?" => { default: false },
      "reader.unpublish_private_pages?" => { default: true },
      "reader.searchable_columns" => { default: "forename surname email" },
      "email.layout" => { select_from: LAYOUTS, allow_blank: true },
      "email.name" => { allow_blank: false },
      "email.address" => { allow_blank: false }
    }.freeze

    module_function

    # Adds the definitions, leaving any another extension made first, as
    # Radiant's own definitions are added.
    def register(definitions = ::Radiant::Config.definitions)
      DEFINITIONS.each do |key, options|
        next if definitions[key] && !definitions[key].empty?

        definitions[key] = ::Radiant::Config::Definition.new(options.merge(definer: "radiant_reader"))
      end
    end

    # The defaults as the config table stores them: true and false as
    # "true" and "false", as Radiant::Config#value= saves them.
    def defaults = DEFINITIONS.filter_map { |key, options| [key, options[:default].to_s] unless options[:default].nil? }.to_h

    # Stores each default whose setting the site doesn't have. A setting
    # the site has, even blank, is left alone. Gives the keys stored.
    def store_defaults(table = ConfigRow)
      have = table.where(key: defaults.keys).pluck(:key)
      (defaults.keys - have).each { |key| table.create!(key:, value: defaults[key]) }
    end

    # The config table, without Radiant::Config's validation and cache.
    class ConfigRow < ::ActiveRecord::Base
      self.table_name = "config"
    end
  end
end
