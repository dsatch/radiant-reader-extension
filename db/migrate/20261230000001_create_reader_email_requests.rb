# What people have asked to be emailed: a code to sign in with, or a new
# password (RadiantReader::EmailRequest). And the setting for the codes,
# reader.sign_in_codes?, on. Opening the settings page before this has run
# stores it blank, so a blank one is filled in too.
class CreateReaderEmailRequests < ActiveRecord::Migration[8.0]
  def up
    create_table :reader_email_requests do |t|
      t.string :purpose, null: false, limit: 20
      t.string :address_digest, null: false, limit: 64
      t.string :ip_digest, null: false, limit: 64
      t.string :browser_digest, limit: 64
      t.string :code_digest, limit: 64
      t.integer :reader_id
      t.integer :tries, null: false, default: 0
      t.datetime :expires_at, null: false
      t.datetime :created_at, null: false
      t.index :browser_digest, unique: true
      t.index %i[address_digest created_at]
      t.index %i[ip_digest created_at]
      t.index :created_at
    end

    RadiantReader::Settings.store_defaults
    RadiantReader::Settings::ConfigRow.where(key: "reader.sign_in_codes?", value: [nil, ""]).update_all(value: "true")
    FileUtils.touch(Radiant::Config.cache_file) if File.exist?(Radiant::Config.cache_file)
  end

  # The setting stays: a site may have changed it since.
  def down = drop_table(:reader_email_requests)
end
