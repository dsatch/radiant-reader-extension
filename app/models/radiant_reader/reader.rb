module RadiantReader
  # A site visitor's account, from the old app/models/reader.rb. The rules
  # are in RadiantReader::Accounts (names, checks, directory, addresses)
  # and RadiantReader::Passwords; this class finds and saves.
  #
  # Signing in is RadiantReader::ReaderSession. The imported scope is
  # left out: its old_id column is NZFFA's, not the reader's. vCards were
  # dropped (Dean, 16 Dec 2026).
  class Reader < ActiveRecord::Base
    include PhotoUpload
    include ::UserActionStamps # Radiant's created_by / updated_by stamps

    attr_accessor :email_field, :newly_activated, :skip_user_update, :keep_user_password
    attr_reader :password, :password_confirmation

    belongs_to :user, class_name: "::User", optional: true
    belongs_to :created_by, class_name: "::User", optional: true
    belongs_to :updated_by, class_name: "::User", optional: true
    has_many :message_readers
    has_many :messages, through: :message_readers
    has_many :memberships
    has_many :groups, -> { distinct }, through: :memberships
    accepts_nested_attributes_for :memberships

    default_scope { order(:name) }

    scope :active, -> { where.not(activated_at: nil) }
    scope :inactive, -> { where(activated_at: nil) }
    scope :disabled, -> { where(disabled: true) }
    scope :enabled, -> { where(disabled: false) }
    scope :search, ->(query) { where(*Accounts.search_conditions(::Radiant::Config["reader.searchable_columns"], query)) }
    # Was Reader.except, which now means something else in Rails.
    scope :except_readers, ->(readers) { where.not(id: [readers].flatten.compact.map(&:id)) }
    # Was Reader.in_groups, which Rails relations already have (Active
    # Support's array splitter).
    scope :in_any_group, ->(groups) { where(id: Membership.where(group_id: group_ids_of(groups)).select(:reader_id)) }
    scope :also_in_group, ->(group) { where(id: Membership.where(group_id: group.id).select(:reader_id)) }
    scope :in_all_groups, lambda { |groups|
      group_ids_of(groups).inject(all) { |readers, id| readers.where(id: Membership.where(group_id: id).select(:reader_id)) }
    }

    before_validation :combine_names
    before_validation :set_tokens
    before_save :reset_perishable_token, unless: :disable_perishable_token_maintenance?
    before_update :update_user
    validate do
      others = self.class.unscoped.where.not(id:)
      checks = Accounts.errors(self, new_record: new_record?, password_changed: password_changed?,
                               nickname_taken: others.exists?(nickname:),
                               email_user: ::User.find_by(email:), email_reader: self.class.unscoped.find_by(email:),
                               own_user: user, own: self)
      checks.each { |field, error, options| errors.add(field, error, **options) }
      if password_changed? && password.to_s.bytesize > Passwords::MAX_BYTES
        errors.add(:password, :too_long, count: Passwords::MAX_BYTES)
      end
    end

    # The reader signed in for this request (see Current).
    def self.current = Current.reader
    def self.current=(reader)
      Current.reader = reader
    end

    def self.group_ids_of(groups) = groups.map { _1.is_a?(Group) ? _1.id : _1 }

    def self.find_by_nickname_or_email(nickname_or_email)
      where(nickname: nickname_or_email).or(where(email: nickname_or_email)).first
    end

    # The reader for an admin user, made and activated if there isn't one,
    # with the user's name, email, notes and created_at. Readers and users
    # now both use bcrypt, so the reader shares the user's password hash.
    def self.for_user(user)
      reader = find_by(user_id: user.id)
      return reader if reader

      reader = new(user_id: user.id)
      (Accounts::USER_COLUMNS - %w[password password_confirmation]).each { reader[_1] = user.public_send(_1) }
      reader.crypted_password = user.password_digest
      reader.activated_at = reader.created_at
      reader.save!(validate: false)
      reader
    end

    def self.visible_to(reader = nil)
      case directory = Accounts.directory(::Radiant::Config["reader.directory_visibility"], reader)
      when :all then all
      when :none then none
      else in_any_group(directory.last)
      end
    end

    # Passwords.

    # As authlogic did: a blank password changes nothing.
    def password=(password)
      return if Accounts.blank?(password)

      @password = password
      @password_changed = true
      self.crypted_password = Passwords.digest(password)
      self.password_salt = nil
      self.persistence_token = Passwords.hex_token
    end

    def password_confirmation=(confirmation)
      @password_confirmation = confirmation
    end

    def password_changed? = !!@password_changed

    # Whether the attempt is the reader's password. An old authlogic hash
    # that matches is replaced with bcrypt, saved without the other checks,
    # as authlogic did when moving a password to a new hash.
    def valid_password?(attempt)
      result = Passwords.check(crypted_password, password_salt, attempt)
      if result == :legacy && persisted?
        self.password = attempt
        save!(validate: false)
      end
      !result.nil?
    end

    # A random password, kept in clear_password for the welcome message.
    def create_password!
      token = Passwords.friendly_token
      self.password = token
      self.clear_password = self.password_confirmation = token
      save! unless new_record?
      clear_password
    end

    def reset_perishable_token = self.perishable_token = Passwords.friendly_token

    def reset_perishable_token!
      reset_perishable_token
      save!(validate: false)
    end

    def disable_perishable_token_maintenance? = inactive? && !new_record?

    def generate_email_field_name = self.email_field = Passwords.friendly_token

    # Who and what the reader can see.

    def visible_to?(reader = nil)
      Accounts.visible_to?(self, reader, in_directory: self.class.visible_to(reader).exists?(id))
    end

    def can_see?(this) = Accounts.can_see?(groups.to_a, this.groups.to_a)
    def in_any_of_these_groups?(grouplist) = (grouplist & groups.to_a).any?
    def membership_of(group) = memberships.of(group).first
    def has_group?(group) = !membership_of(group).nil?
    alias is_in? has_group?
    def is_grouped? = groups.any?

    # Names and addresses.

    def preferred_name = Accounts.preferred_name(self)
    def preferred_informal_name = Accounts.preferred_informal_name(self)
    def postal_address? = Accounts.postal_address?(self)
    def postal_address = Accounts.postal_address(self)
    def filename = Accounts.filename(self)
    def join_name_parts = Accounts.join_name_parts(forename, surname)

    def activated? = Accounts.activated?(self)
    def inactive? = Accounts.inactive?(self)
    def newly_activated? = !!newly_activated

    # Activating sends the welcome message, if the site has one, and each
    # group's welcome. Without one this failed, once the reader was
    # activated, and they saw an error page (Dean, 2 Jan 2027). Either way
    # the emailed link's token is renewed, so the link works once.
    def activate!
      self.activated_at = Accounts.activation_time
      self.newly_activated = true
      save!
      Message.functional("welcome") ? send_welcome_message : reset_perishable_token!
      send_group_welcomes
    end

    %i[activation invitation welcome password_reset].each do |function|
      define_method(:"send_#{function}_message") { send_functional_message(function) }
    end

    def send_group_invitation_message(group = nil) = send_functional_message("group_invitation", group)

    # Sends the message for a function: the group's own, or the site's (see
    # Message.functional). The emailed link's token is renewed first. With
    # no such message it raises, as before; a failed send gives false.
    def send_functional_message(function, group = nil)
      reset_perishable_token!
      message = Message.functional(function, group)
      raise StandardError, "No #{function} message could be found" unless message

      message.sent_for = group
      message.deliver_to(self)
    end

    def is_user? = !user.nil?
    def is_admin? = is_user? && user.admin?

    # Whether this is their admin user's password.
    def user_password?(password)
      is_user? && !!user.authenticate(password)
    rescue BCrypt::Errors::InvalidHash
      false
    end

    # From the groups themselves: MySQL refuses to list each id once while
    # sorting by the groups' positions, which aren't in the list.
    def group_ids = groups.map(&:id)

    # The first of their groups' home pages that's published. The outer
    # group's comes first when two groups have the same place in the order.
    def find_homepage = groups.with_home_page.sort_by { [_1.position.to_i, _1.depth, _1.id] }.map(&:homepage).find { _1&.published? }
    def home_url = find_homepage&.url

    # The directory as CSV. No access checks are made here.
    def self.csv_for(readers = [])
      Accounts.csv(readers, header: ->(column) { I18n.t("activerecord.attributes.radiant_reader/reader.#{column}") })
    end

    # Called by the admin user's hook when the user is saved. As before, a
    # change that fails the reader's checks isn't copied.
    def update_from_user(attributes)
      self.skip_user_update = true
      update(attributes)
    ensure
      self.skip_user_update = false
    end

    private

    def send_group_welcomes = groups.each { |group| group.send_welcome_to(self) }

    def combine_names
      self.name, self.forename, self.surname =
        Accounts.combine_names(name:, forename:, surname:, changed: changed)
    end

    def set_tokens
      self.persistence_token = Passwords.hex_token if Accounts.blank?(persistence_token)
      self.single_access_token = Passwords.friendly_token if Accounts.blank?(single_access_token)
    end

    # Copies the changed shared columns to the reader's admin user.
    def update_user
      return if user.nil? || skip_user_update

      updates = Accounts.user_updates(changed:, attributes:, crypted_password_changed: crypted_password_changed?,
                                      password:)
      updates.delete("password") if keep_user_password
      user.update_from_reader(updates) if updates.any?
    end
  end
end
