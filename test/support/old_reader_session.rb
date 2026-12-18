# The old ReaderSession, run on authlogic 2.1.11's own session code for the
# side-by-side tests. The modules that make up a session's rules are copied
# unchanged into test/legacy/authlogic/session (MIT licence, in
# test/legacy/authlogic). authlogic's base class, which strings them
# together with Rails 2's callbacks, can't load on Rails 8, so OldSession
# below does that part, following authlogic 2.1.11's Foundation, Callbacks,
# Validation, Existence, Persistence, Klass and Scopes, cut down to what
# these modules call.
module Authlogic
  # authlogic's translations, under authlogic: in the locale files.
  module I18n
    def self.t(key, options = {}) = ::I18n.t(key, **options, scope: :authlogic)
  end

  module Session; end
end

%w[params cookies session http_auth password unauthorized_record magic_states brute_force_protection
   magic_columns perishable_token].each do |name|
  require_relative "../legacy/authlogic/session/#{name}"
end

module OldSession
  # authlogic's errors: messages added to fields or :base.
  class Errors
    include Enumerable

    def initialize = @list = []
    def add(field, message) = @list << [field.to_sym, message]
    def clear = @list.clear
    def each(&) = @list.each(&)
    def count = @list.size
    def size = @list.size
    def empty? = @list.empty?
  end

  # The reader model as authlogic saw it: an acts_as_authentic class with
  # no login column, so readers sign in by email, in UTC.
  class Klass < SimpleDelegator
    def login_field = nil
    def email_field = :email
    def default_timezone = :utc
  end

  def self.included(base)
    base.extend(ClassMethods)
  end

  module ClassMethods
    attr_accessor :configured_password_methods

    def rw_config(key, value, default_value = nil, read_value = nil)
      @config ||= {}
      if value == read_value
        @config.key?(key) ? @config[key] : default_value
      else
        @config[key] = value
      end
    end

    def callbacks = @callbacks ||= Hash.new { |hash, kind| hash[kind] = [] }

    %i[persist validate before_save after_save after_destroy after_persisting].each do |kind|
      define_method(kind) { |name, options = {}| callbacks[kind] << [name, options] }
    end

    def klass = Klass.new(RadiantReader::Reader)
    def guessed_klass_name = "Reader"

    def find(controller)
      session = new(controller)
      session if session.persisting?
    end
  end

  attr_accessor :new_session, :priority_record
  attr_reader :controller, :record

  def initialize(controller, *args)
    @controller = controller
    @new_session = true
    self.credentials = args unless args.empty?
  end

  def credentials=(values); end

  def errors = @errors ||= Errors.new
  def klass = self.class.klass
  def klass_name = "Reader"
  def new_session? = new_session != false
  def attempted_record = @attempted_record
  def attempted_record=(value)
    @attempted_record = value
  end

  def record=(value)
    @record = value
  end

  def valid?
    errors.clear
    self.attempted_record = nil
    run(:validate)
    ensure_authentication_attempted
    save_record(attempted_record)
    errors.size.zero?
  end

  def save
    result = if valid?
               self.record = attempted_record
               run(:before_save)
               run(:after_save)
               save_record
               self.new_session = false
               true
             else
               false
             end
    yield result if block_given?
    result
  end

  def persisting?
    return true unless record.nil?

    self.attempted_record = nil
    run(:persist) { |result| result == true }
    ensure_authentication_attempted
    return false unless errors.empty? && !attempted_record.nil?

    self.record = attempted_record
    run(:after_persisting)
    save_record
    self.new_session = false
    true
  end

  def destroy
    save_record
    errors.clear
    @record = nil
    run(:after_destroy)
    true
  end

  private

  # Runs a kind of callback in the order the modules added them, minding
  # :if and :unless; for persist, until one succeeds.
  def run(kind)
    self.class.callbacks[kind].each do |name, options|
      next if options[:if] && !send(options[:if])
      next if options[:unless] && send(options[:unless])

      result = send(name)
      return if block_given? && yield(result)
    end
  end

  def ensure_authentication_attempted
    return unless errors.empty? && attempted_record.nil?

    errors.add(:base, Authlogic::I18n.t("error_messages.no_authentication_details",
                                        default: "You did not provide any details for authentication."))
  end

  # Rails 2's save(false), and its find_by_ methods.
  def save_record(alternate_record = nil)
    r = alternate_record || record
    r.save(validate: false) if r&.changed? && !r.readonly?
  end

  def search_for_record(method, value) = klass.__getobj__.public_send(method, value)

  def build_key(last_part) = last_part
end

# The old app/models/reader_session.rb, on the code above.
class OldReaderSession
  include OldSession
  include Authlogic::Session::Params
  include Authlogic::Session::Cookies
  include Authlogic::Session::Session
  include Authlogic::Session::HttpAuth
  include Authlogic::Session::Password
  include Authlogic::Session::UnauthorizedRecord
  include Authlogic::Session::MagicStates
  include Authlogic::Session::BruteForceProtection
  include Authlogic::Session::MagicColumns
  include Authlogic::Session::PerishableToken

  find_by_login_method :find_by_nickname_or_email

  def self.create!(reader, controller)
    session = new(controller, reader)
    session.save || raise("invalid: #{session.errors.to_a.inspect}")
    session
  end
end
