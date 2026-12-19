# The reader settings' defaults, stored once where a site doesn't have them,
# as Radiant 1 stored them each time the site started (see
# RadiantReader::Settings). An existing site's own values are left alone.
class StoreReaderSettingDefaults < ActiveRecord::Migration[8.0]
  def up
    stored = RadiantReader::Settings.store_defaults
    say "stored reader setting defaults: #{stored.join(', ')}" if stored.any?
    FileUtils.touch(Radiant::Config.cache_file) if stored.any? && File.exist?(Radiant::Config.cache_file)
  end

  # The settings stay: a site may have changed them since.
  def down; end
end
