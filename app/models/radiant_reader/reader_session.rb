module RadiantReader
  # A reader's signed-in session, from the old app/models/reader_session.rb.
  # That was an authlogic 2.1 session finding readers by nickname or email;
  # authlogic isn't used any more, so the rules it applied to readers are
  # here, in the same order, and tested side by side with authlogic's own
  # code (test/rails/reader_session_test.rb):
  #
  # - Signing in takes a nickname or email address and a password. Blank
  #   fields, an unknown reader and a wrong password are errors on the
  #   field, worded by the reader's locale file.
  # - After 50 failed attempts in a row the reader can't sign in for two
  #   hours from the last attempt, even with the right password, and each
  #   attempt in that time starts the two hours again.
  # - A successful sign-in counts the login, clears the failures, keeps the
  #   last and current sign-in times and addresses, and renews the token
  #   that activation and password reset links use.
  # - The reader is remembered in the Rails session and in a cookie: a
  #   browser-session cookie, or one that lasts three months when
  #   "remember me" is ticked. Both hold the reader's persistence token,
  #   which a password change renews, signing the reader out everywhere.
  #   As Dean decided (19 Dec 2026), the cookie is now hidden from page
  #   scripts (httponly), sent only over HTTPS when the site is served over
  #   HTTPS, and not sent with other sites' requests (SameSite=Lax);
  #   authlogic set none of these.
  # - A request can also sign in with HTTP basic authentication, and an
  #   RSS or Atom request with the reader's single access token in the
  #   reader_credentials parameter, for that request only.
  # - Each request a reader makes records its time in last_request_at.
  #   Authlogic saved the reader to do it, which renewed the token in the
  #   reader's emailed activation and reset links, so a link stopped
  #   working if the reader went on browsing while signed in. As Dean
  #   decided (19 Dec 2026), only the time is written now, so the token
  #   changes when the reader signs in, activates, resets or is saved.
  class ReaderSession
    extend ActiveModel::Translation # its name and field names, for forms and errors
    include ActiveModel::Conversion

    class Invalid < StandardError; end

    KEY = "reader_credentials".freeze
    FAILED_LOGINS_LIMIT = 50
    FAILED_LOGIN_BAN_FOR = 2.hours
    REMEMBER_ME_FOR = 3.months
    SINGLE_ACCESS_TYPES = %w[application/rss+xml application/atom+xml].freeze

    attr_accessor :email, :remember_me
    attr_writer :password
    attr_reader :record, :attempted_record, :errors

    # The form never shows the password tried, as with authlogic.
    def password = nil

    # The signed-in reader, or nil.
    def self.find(controller)
      session = new(controller)
      session if session.persisting?
    end

    # Signs in a reader without a password (after activation or a password
    # reset, or for an admin user's reader).
    def self.create!(reader, controller)
      session = new(controller, reader)
      session.save || raise(Invalid, session.errors.full_messages.join(", "))
      session
    end

    def initialize(controller, credentials = nil)
      @controller = controller
      @errors = ActiveModel::Errors.new(self)
      self.credentials = credentials if credentials
    end

    # A reader, or the form's fields: email, password and remember_me.
    # Blank email and password are ignored, as authlogic did.
    def credentials=(value)
      if value.is_a?(Reader)
        @unauthorized_record = value
      else
        fields = value.to_h.with_indifferent_access
        self.remember_me = fields[:remember_me] if fields.key?(:remember_me)
        self.email = fields[:email] if fields[:email].present?
        self.password = fields[:password] if fields[:password].present?
      end
    end

    def reader = record
    def model_name = self.class.model_name
    def persisted? = false
    def remember_me? = [true, "true", "1"].include?(remember_me)
    def remember_me_until = (REMEMBER_ME_FOR.from_now if remember_me?)
    def invalid_password? = @invalid_password == true

    # Whether the reader wasn't found or the password was wrong, so the
    # sign-in page can say so without saying which (Dean, 19 Dec 2026).
    def unrecognised? = @unrecognised == true

    # Checks the credentials and, if they're right, signs the reader in.
    def save
      result = if valid?
                 @record = attempted_record
                 update_info
                 record.last_request_at = now
                 save_cookie
                 update_session
                 record.reset_perishable_token unless record.disable_perishable_token_maintenance?
                 save_record
                 true
               else
                 false
               end
      yield result if block_given?
      result
    end

    # Whether a reader is signed in for this request, by the single access
    # token, the cookie, the session or HTTP basic authentication, tried in
    # that order.
    def persisting?
      return true if record

      @attempted_record = nil
      persist_by_params || persist_by_cookie || persist_by_session || persist_by_http_auth
      ensure_authentication_attempted
      return false unless errors.empty? && attempted_record

      @record = attempted_record
      update_session unless @single_access
      record_request
      true
    end

    # Signs out.
    def destroy
      save_record
      errors.clear
      @record = nil
      cookies.delete(KEY)
      update_session
      true
    end

    def valid?
      errors.clear
      @attempted_record = nil
      @unrecognised = false
      validate_by_password if authenticating_with_password?
      @attempted_record = @unauthorized_record if @unauthorized_record
      validate_magic_states
      attempted_record.failed_login_count = 0 if exceeded_failed_logins_limit? && !being_brute_force_protected?
      validate_failed_logins if being_brute_force_protected?
      increase_failed_login_count
      ensure_authentication_attempted
      save_record(attempted_record)
      errors.empty?
    end

    # For ActiveModel::Errors.
    def read_attribute_for_validation(attribute) = public_send(attribute)

    private

    def now = Time.now.utc

    # A Rails controller keeps its cookies private.
    def cookies = @controller.send(:cookies)

    def t(key, default) = I18n.t("authlogic.error_messages.#{key}", default:)

    def authenticating_with_password? = !email.nil? || !@password.nil?

    def validate_by_password
      @invalid_password = false
      errors.add(:email, t(:login_blank, "cannot be blank")) if email.blank?
      errors.add(:password, t(:password_blank, "cannot be blank")) if @password.blank?
      return if errors.any?

      @attempted_record = Reader.find_by_nickname_or_email(email)
      if attempted_record.nil?
        @unrecognised = true
        errors.add(:email, t(:login_not_found, "is not valid"))
      elsif !attempted_record.valid_password?(@password)
        @invalid_password = @unrecognised = true
        errors.add(:password, t(:password_invalid, "is not valid"))
      end
    end

    # authlogic refused readers whose active?, approved? or confirmed? was
    # false; readers have none of these, so this never refuses one today.
    def validate_magic_states
      return if attempted_record.nil?

      %i[active approved confirmed].each do |status|
        next unless attempted_record.respond_to?(:"#{status}?") && !attempted_record.public_send(:"#{status}?")

        errors.add(:base, t(:"not_#{status}", "Your account is not #{status}"))
        return
      end
    end

    def exceeded_failed_logins_limit?
      !attempted_record.nil? && attempted_record.failed_login_count.to_i >= FAILED_LOGINS_LIMIT
    end

    def being_brute_force_protected?
      exceeded_failed_logins_limit? && attempted_record.updated_at >= FAILED_LOGIN_BAN_FOR.ago
    end

    def validate_failed_logins
      errors.clear
      errors.add(:base, t(:consecutive_failed_logins_limit_exceeded,
                          "Consecutive failed logins limit exceeded, account has been temporarily disabled."))
    end

    def increase_failed_login_count
      return unless invalid_password?

      attempted_record.failed_login_count = attempted_record.failed_login_count.to_i + 1
    end

    def ensure_authentication_attempted
      return unless errors.empty? && attempted_record.nil?

      errors.add(:base, t(:no_authentication_details, "You did not provide any details for authentication."))
    end

    def update_info
      record.login_count = record.login_count.blank? ? 1 : record.login_count + 1
      record.failed_login_count = 0
      record.last_login_at = record.current_login_at
      record.current_login_at = now
      record.last_login_ip = record.current_login_ip
      record.current_login_ip = @controller.request.remote_ip
    end

    def save_cookie
      cookies[KEY] = { value: "#{record.persistence_token}::#{record.id}", expires: remember_me_until,
                                   secure: @controller.request.ssl?, httponly: true, same_site: :lax }
    end

    def update_session
      @controller.session[KEY] = record&.persistence_token
      @controller.session["#{KEY}_id"] = record&.id
    end

    # Saves without the reader's checks, as authlogic did.
    # The request's time, and updated_at as a save would set it (the
    # lockout's two hours count from updated_at), without the save
    # callbacks that renew the perishable token.
    def record_request
      return if record.readonly?

      record.update_columns(last_request_at: now, updated_at: now)
    end

    def save_record(reader = record)
      reader.save(validate: false) if reader&.changed? && !reader.readonly?
    end

    # A reader found by id must have the token too.
    def persist_with(token, id)
      reader = id.nil? ? Reader.find_by(persistence_token: token) : Reader.find_by(id:)
      @unauthorized_record = reader if reader && reader.persistence_token == token
      valid?
    end

    def persist_by_params
      token = @controller.params[KEY]
      return false unless token && SINGLE_ACCESS_TYPES.include?(@controller.request.format.to_s)

      @unauthorized_record = Reader.find_by(single_access_token: token)
      @single_access = valid?
    end

    def persist_by_cookie
      token, id = cookies[KEY]&.split("::")
      token.blank? ? false : persist_with(token, id)
    end

    def persist_by_session
      token, id = [@controller.session[KEY], @controller.session["#{KEY}_id"]].compact
      token.nil? ? false : persist_with(token, id)
    end

    def persist_by_http_auth
      @controller.send(:authenticate_with_http_basic) do |login, password|
        if login.present? && password.present?
          self.email = login
          self.password = password
          return valid?
        end
      end
      false
    end
  end
end
