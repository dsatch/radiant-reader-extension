module RadiantReader
  # Added to Radiant's User (see the engine), from the old lib/reader_user.rb:
  # an admin user's reader account, kept in step with the user. When a user
  # is saved, the name, email, notes and created_at that changed are copied
  # to their reader, and a changed password's hash too, since readers and
  # users now both use bcrypt (the old code copied Radiant 1's hash into
  # the reader's password, as if it were the password).
  module UserLink
    extend ActiveSupport::Concern

    included do
      has_one :reader, class_name: "RadiantReader::Reader", dependent: :nullify
      attr_accessor :skip_reader_update
      before_save :update_reader
    end

    # Called by the reader when the reader is saved. As before, a change
    # that fails the user's checks isn't copied.
    def update_from_reader(attributes)
      self.skip_reader_update = true
      update(attributes)
    ensure
      self.skip_reader_update = false
    end

    private

    def update_reader
      return if new_record? || reader.nil? || skip_reader_update

      changes = attributes.slice(*(Accounts::USER_COLUMNS & changed))
      changes.merge!("crypted_password" => password_digest, "password_salt" => nil) if password_digest_changed?
      reader.update_from_user(changes) if changes.any?
    end
  end
end
