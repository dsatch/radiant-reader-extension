# The reader extension's tables as its 37 old migrations (in legacy/db/
# migrate) and the old reader_group extension it absorbed left them, in one
# migration for new sites. Column names, types and defaults are unchanged,
# so the models work with an existing site's data.
#
# An existing site already has these tables, so each is created only if
# it's missing: upgrading a site runs this as a no-op. Columns other
# extensions added to these tables (such as the membership manager's) are
# theirs to create.
class CreateReaderTables < ActiveRecord::Migration[8.0]
  def change
    unless table_exists?(:readers)
      create_table :readers do |t|
        t.integer  :site_id
        t.integer  :user_id
        t.string   :honorific
        t.string   :name, limit: 100
        t.string   :forename
        t.string   :surname
        t.string   :nickname
        t.string   :email
        t.text     :description
        t.text     :notes
        t.boolean  :trusted, default: true
        t.boolean  :receive_email, default: false
        t.boolean  :receive_essential_email, default: true
        t.boolean  :disabled
        t.datetime :activated_at
        t.string   :provisional_password
        t.string   :clear_password
        t.string   :crypted_password
        t.string   :password_salt
        t.string   :session_token
        t.string   :persistence_token, null: false, default: ""
        t.string   :single_access_token, null: false, default: ""
        t.string   :perishable_token, null: false, default: ""
        t.integer  :login_count, null: false, default: 0
        t.integer  :failed_login_count, null: false, default: 0
        t.datetime :last_request_at
        t.datetime :current_login_at
        t.datetime :last_login_at
        t.string   :current_login_ip
        t.string   :last_login_ip
        t.string   :phone
        t.string   :mobile
        t.string   :organisation
        t.string   :post_organisation
        t.string   :post_line1
        t.string   :post_line2
        t.string   :post_city
        t.string   :post_province
        t.string   :postcode
        t.string   :post_country
        t.boolean  :unshareable
        t.text     :unshared
        t.date     :dob
        t.boolean  :dob_secret
        t.integer  :created_by_id
        t.integer  :updated_by_id
        t.datetime :created_at
        t.datetime :updated_at
      end
      add_index :readers, :session_token, name: "session_token"
    end

    unless table_exists?(:groups)
      create_table :groups do |t|
        t.integer  :site_id
        t.string   :name
        t.string   :slug
        t.text     :description
        t.text     :notes
        t.text     :invitation
        t.boolean  :public
        t.integer  :homepage_id
        t.string   :ancestry
        t.integer  :position
        t.integer  :lock_version
        t.integer  :created_by_id
        t.integer  :updated_by_id
        t.datetime :created_at
        t.datetime :updated_at
      end
      add_index :groups, :ancestry
    end

    unless table_exists?(:memberships)
      create_table :memberships do |t|
        t.integer :group_id
        t.integer :reader_id
        t.string  :role
        t.boolean :admin
      end
      add_index :memberships, :group_id
      add_index :memberships, :reader_id
    end

    unless table_exists?(:permissions)
      create_table :permissions do |t|
        t.integer :group_id
        t.integer :permitted_id
        t.string  :permitted_type
      end
    end

    unless table_exists?(:messages)
      create_table :messages do |t|
        t.integer  :site_id
        t.string   :subject
        t.text     :body
        t.text     :filter_id
        t.string   :function_id
        t.integer  :status_id, default: 1
        t.integer  :layout_id
        t.datetime :sent_at
        t.integer  :lock_version
        t.integer  :created_by_id
        t.integer  :updated_by_id
        t.datetime :created_at
        t.datetime :updated_at
      end
    end

    unless table_exists?(:message_readers)
      create_table :message_readers do |t|
        t.integer  :site_id
        t.integer  :message_id
        t.integer  :reader_id
        t.datetime :sent_at
      end
    end

    unless table_exists?(:reader_message_deliveries)
      create_table :reader_message_deliveries do |t|
        t.integer :message_id
        t.text    :target_group_ids
        t.timestamps null: true
      end
    end
  end
end
