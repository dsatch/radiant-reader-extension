# The registration limits' defaults (see RadiantReader::RegistrationLimits).
# Opening the settings page before this has run stores them blank, which
# would turn them off, so blank ones are filled in too.
class StoreRegistrationLimits < ActiveRecord::Migration[8.0]
  LIMITS = %w[reader.registration_seconds reader.registrations_per_hour].freeze

  def up
    RadiantReader::Settings.store_defaults
    LIMITS.each do |key|
      RadiantReader::Settings::ConfigRow.where(key:, value: [nil, ""]).update_all(value: RadiantReader::Settings.defaults.fetch(key))
    end
    FileUtils.touch(Radiant::Config.cache_file) if File.exist?(Radiant::Config.cache_file)
  end

  # The settings stay: a site may have changed them since.
  def down; end
end
