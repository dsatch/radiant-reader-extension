# The setting for pages whose only group is deleted
# (reader.unpublish_private_pages?), on. Opening the settings page before
# this has run stores it blank, which would turn it off, so a blank one is
# filled in too.
class StoreUnpublishPrivatePages < ActiveRecord::Migration[8.0]
  def up
    RadiantReader::Settings.store_defaults
    RadiantReader::Settings::ConfigRow.where(key: "reader.unpublish_private_pages?", value: [nil, ""]).update_all(value: "true")
    FileUtils.touch(Radiant::Config.cache_file) if File.exist?(Radiant::Config.cache_file)
  end

  # The setting stays: a site may have changed it since.
  def down; end
end
