require "rails/test_helper"
require_relative "../support/old_reader_session"

module RadiantReader
  # Signing in, side by side with the old ReaderSession on authlogic 2.1.11's
  # own session code (test/support/old_reader_session.rb). Each case runs
  # both from the same database, and compares what they return, their
  # errors, what they change on the reader, and the session and cookies
  # they leave. The cookie's options differ as decided: hidden from page
  # scripts, HTTPS-only on HTTPS, SameSite=Lax (checked on their own).
  class ReaderSessionTest < ActiveSupport::TestCase
    # A Rails controller, as both sessions see it.
    class FakeController
      class Cookies < Hash
        def options = @options ||= {}

        def []=(key, value)
          options[key] = value.is_a?(Hash) ? value.except(:value) : {}
          super(key, value.is_a?(Hash) ? value[:value] : value)
        end

        def delete(key, _options = {})
          options.delete(key)
          super(key)
        end
      end

      Request = Struct.new(:remote_ip, :format, :ssl) do
        def ssl? = !!ssl
      end

      attr_reader :session, :cookies, :params, :request

      def initialize(session: {}, cookies: {}, params: {}, format: "text/html", basic: nil, ssl: false)
        @session = session.dup
        @cookies = Cookies.new.merge!(cookies)
        @params = params
        @request = Request.new("203.0.113.5", format, ssl)
        @basic = basic
      end

      def authenticate_with_http_basic
        yield(*@basic) if @basic
      end

      # What authlogic 2.1's Rails adapter asked of a controller.
      def cookie_domain = nil
      def responds_to_last_request_update_allowed? = false
      def responds_to_single_access_allowed? = false
      def request_content_type = request.format.to_s
    end

    COLUMNS = %w[login_count failed_login_count last_request_at current_login_at last_login_at current_login_ip
                 last_login_ip clear_password updated_at].freeze

    setup do
      travel_to Time.utc(2026, 12, 19, 9, 30)
      @ann = Reader.create!(name: "Ann Smith", nickname: "annie", email: "ann@example.nz", password: "Pinewood7",
                            password_confirmation: "Pinewood7", activated_at: 1.year.ago)
      @ann.update_columns(current_login_at: 1.week.ago, current_login_ip: "198.51.100.7", login_count: 4,
                          last_request_at: 1.day.ago, updated_at: 1.day.ago)
      @bo = Reader.create!(name: "Bo Li", email: "bo@example.nz", password: "Kauri88", password_confirmation: "Kauri88")
    end

    teardown { travel_back }

    # What a session does, given the session class and a fresh controller.
    def outcome(controller_options = {})
      result = nil
      ActiveRecord::Base.transaction(requires_new: true) do
        before = Reader.order(:id).map { [_1.id, _1.perishable_token, _1.persistence_token, _1.crypted_password] }
        controller = FakeController.new(**controller_options)
        session = yield(controller)
        readers = Reader.order(:id).to_a
        tokens = readers.to_h { [_1.persistence_token, "<#{_1.nickname || _1.forename} token>"] }
        hide = ->(value) { tokens.reduce(value.to_s) { |text, (token, name)| token.blank? ? text : text.gsub(token, name) } }
        result = {
          returned: session.is_a?(Array) ? session.first : session,
          errors: session.is_a?(Array) ? session.last.errors.map { |e| e.respond_to?(:attribute) ? [e.attribute, e.message] : e } : nil,
          readers: readers.zip(before).map do |reader, (_, perishable, persistence, crypted)|
            reader.attributes.slice(*COLUMNS).merge(
              "perishable token renewed" => reader.perishable_token != perishable,
              "persistence token renewed" => reader.persistence_token != persistence,
              "password rehashed" => reader.crypted_password != crypted,
              "bcrypt" => reader.crypted_password.start_with?("$2")
            )
          end,
          session: controller.session.transform_values { hide.(_1) },
          cookies: controller.cookies.transform_values { hide.(_1) },
          cookie_options: controller.cookies.options.transform_values { _1.slice(:expires) },
          cookie_flags: controller.cookies.options.transform_values { _1.except(:expires) }
        }
        raise ActiveRecord::Rollback
      end
      result
    end

    # Signs in with the form's fields, both ways.
    def sign_in(fields, **controller_options)
      [OldReaderSession, ReaderSession].map do |klass|
        outcome(controller_options) do |controller|
          session = klass.new(controller, fields)
          [session.save, session]
        end
      end
    end

    # Finds the signed-in reader, both ways.
    def find(**controller_options)
      [OldReaderSession, ReaderSession].map do |klass|
        outcome(controller_options) { |controller| klass.find(controller)&.record&.name }
      end
    end

    # The same as authlogic, apart from the decided change: finding the
    # signed-in reader no longer renews the token in their emailed links
    # (Dean, 19 Dec 2026). A failed attempt still saves the failure count,
    # and so still renews it, as before. Says whether the port differs.
    def assert_same_find(pair, message = nil)
      old, new = pair
      authlogic_renewed = new[:returned] && old[:readers].any? { _1["perishable token renewed"] }
      old = old.merge(readers: old[:readers].map { _1.merge("perishable token renewed" => false) }) if new[:returned]
      assert_same_outcome([old, new], message)
      authlogic_renewed
    end

    # The same, apart from the cookie's decided flags.
    def assert_same_outcome(pair, message = nil)
      old, new = pair.map(&:dup)
      flags = [old.delete(:cookie_flags), new.delete(:cookie_flags)]
      assert_equal old, new, message
      flags.first.each_value { assert_equal({ secure: false, httponly: false, domain: nil }, _1) }
      flags.last.each_value { assert_equal({ secure: false, httponly: true, same_site: :lax }, _1, message) }
      old
    end

    test "the cookie is hidden from scripts, HTTPS-only over HTTPS, and same-site, as decided" do
      flags = ->(ssl) { sign_in({ email: "annie", password: "Pinewood7" }, ssl:).last[:cookie_flags]["reader_credentials"] }
      assert_equal({ secure: true, httponly: true, same_site: :lax }, flags.(true))
      assert_equal({ secure: false, httponly: true, same_site: :lax }, flags.(false))
    end

    test "signing in by email or nickname, with and without remember me" do
      [{ email: "ann@example.nz", password: "Pinewood7" },
       { email: "annie", password: "Pinewood7" },
       { email: "ann@example.nz", password: "Pinewood7", remember_me: "1" },
       { email: "ann@example.nz", password: "Pinewood7", remember_me: "0" },
       { email: "ann@example.nz", password: "Pinewood7", remember_me: true },
       { "email" => "annie", "password" => "Pinewood7", "remember_me" => "true" }].each do |fields|
        old = assert_same_outcome(sign_in(fields), fields.inspect)
        assert old[:returned], fields.inspect
      end

      old = assert_same_outcome(sign_in({ email: "annie", password: "Pinewood7", remember_me: "1" }))
      ann = old[:readers].first
      assert_equal [5, 0, "203.0.113.5", "198.51.100.7"], ann.values_at("login_count", "failed_login_count",
                                                                        "current_login_ip", "last_login_ip")
      assert_equal [Time.current, 1.week.ago, Time.current], ann.values_at("current_login_at", "last_login_at", "last_request_at")
      assert ann["perishable token renewed"]
      assert_equal({ "reader_credentials" => "<annie token>", "reader_credentials_id" => @ann.id.to_s }, old[:session])
      assert_equal({ "reader_credentials" => "<annie token>::#{@ann.id}" }, old[:cookies])
      assert_equal 3.months.from_now, old[:cookie_options]["reader_credentials"][:expires]
      assert_nil sign_in({ email: "annie", password: "Pinewood7" }).first[:cookie_options]["reader_credentials"][:expires],
                 "without remember me, the cookie lasts the browser session"
    end

    test "wrong, unknown and blank credentials" do
      [{ email: "ann@example.nz", password: "wrong" },
       { email: "nobody@example.nz", password: "Pinewood7" },
       { email: "", password: "Pinewood7" },
       { email: "ann@example.nz", password: "" },
       { email: "", password: "" },
       { email: "  ", password: "Pinewood7" },
       {},
       { remember_me: "1" }].each do |fields|
        old = assert_same_outcome(sign_in(fields), fields.inspect)
        refute old[:returned], fields.inspect
        assert_empty old[:session]
      end

      I18n.with_locale(:en) do
        assert_equal [[:password, "is not valid"]], sign_in({ email: "annie", password: "wrong" }).last[:errors]
        assert_equal [[:email, "This is not recognised"]], sign_in({ email: "nobody", password: "x" }).last[:errors],
                     "the reader's locale words authlogic's messages"
        assert_equal [[:email, "Please enter your email address or nickname"]],
                     sign_in({ email: "", password: "Pinewood7" }).last[:errors]
        assert_equal [[:password, "Please enter your password"]], sign_in({ email: "annie", password: "" }).last[:errors],
                     "added to the locale, so the sign-in page can show it"
        assert_equal [[:base, "Please enter your email address and password"]],
                     sign_in({ email: "", password: "" }).last[:errors], "blank fields count as not given"
      end
      assert_equal 1, sign_in({ email: "annie", password: "wrong" }).last[:readers].first["failed_login_count"]
    end

    test "fifty failures in a row lock the reader out for two hours from the last" do
      right = { email: "annie", password: "Pinewood7" }
      wrong = { email: "annie", password: "wrong" }
      [[49, 1.minute.ago, wrong], [49, 1.minute.ago, right], [50, 1.minute.ago, right], [50, 1.minute.ago, wrong],
       [50, 119.minutes.ago, right], [50, 121.minutes.ago, right], [50, 121.minutes.ago, wrong],
       [80, 1.hour.ago, right]].each do |count, updated, fields|
        @ann.update_columns(failed_login_count: count, updated_at: updated)
        assert_same_outcome(sign_in(fields), [count, updated, fields].inspect)
      end

      @ann.update_columns(failed_login_count: 50, updated_at: 1.minute.ago)
      old = sign_in(right).first
      refute old[:returned]
      assert_equal [[:base, "Consecutive failed logins limit exceeded, account has been temporarily disabled."]], old[:errors]
      @ann.update_columns(failed_login_count: 50, updated_at: 121.minutes.ago)
      assert sign_in(right).first[:returned], "after two hours the count starts again"
    end

    test "a reader not yet activated can sign in, and keeps the activation link's token" do
      old = assert_same_outcome(sign_in({ email: "bo@example.nz", password: "Kauri88" }))
      assert old[:returned]
      refute old[:readers].last["perishable token renewed"]
    end

    test "an old authlogic password is moved to bcrypt at sign-in" do
      @ann.update_columns(crypted_password: Passwords.sha512("oldpass", "salty"), password_salt: "salty")
      old = assert_same_outcome(sign_in({ email: "annie", password: "oldpass" }))
      assert old[:returned]
      assert old[:readers].first.values_at("password rehashed", "bcrypt", "persistence token renewed").all?
    end

    test "finding the signed-in reader from the session, the cookie, a feed's token or HTTP basic" do
      token = @ann.persistence_token
      cases = [
        { session: { "reader_credentials" => token, "reader_credentials_id" => @ann.id } },
        { session: { "reader_credentials" => token } },
        { session: { "reader_credentials" => "stale", "reader_credentials_id" => @ann.id } },
        { session: { "reader_credentials_id" => @ann.id } },
        { cookies: { "reader_credentials" => "#{token}::#{@ann.id}" } },
        { cookies: { "reader_credentials" => token } },
        { cookies: { "reader_credentials" => "#{token}::#{@bo.id}" } },
        { cookies: { "reader_credentials" => "" } },
        { params: { "reader_credentials" => @ann.single_access_token }, format: "application/rss+xml" },
        { params: { "reader_credentials" => @ann.single_access_token }, format: "application/atom+xml" },
        { params: { "reader_credentials" => @ann.single_access_token } },
        { params: { "reader_credentials" => "nope" }, format: "application/rss+xml" },
        { basic: %w[annie Pinewood7] },
        { basic: %w[annie wrong] },
        { basic: ["", "Pinewood7"] },
        { cookies: { "reader_credentials" => "#{token}::#{@ann.id}" }, session: { "reader_credentials" => "x" } },
        { cookies: { "reader_credentials" => "#{token}::#{@ann.id}" },
          session: { "reader_credentials" => @bo.persistence_token, "reader_credentials_id" => @bo.id } },
        {}
      ]
      renewed = cases.count { |options| assert_same_find(find(**options), options.inspect) }
      assert_equal 9, renewed, "the cases where authlogic renewed the token and the port doesn't"

      both = find(cookies: { "reader_credentials" => "#{token}::#{@ann.id}" },
                  session: { "reader_credentials" => @bo.persistence_token, "reader_credentials_id" => @bo.id }).last
      assert_equal ["Ann Smith", @ann.id.to_s], [both[:returned], both[:session]["reader_credentials_id"]],
                   "the cookie comes before the session, and the session follows it"

      assert_equal "Ann Smith", find(cookies: { "reader_credentials" => "#{token}::#{@ann.id}" }).last[:returned]
      found = find(params: { "reader_credentials" => @ann.single_access_token }, format: "application/rss+xml").last
      assert_equal ["Ann Smith", {}], [found[:returned], found[:session]], "a feed's token signs in for that request only"
      assert_equal Time.current, find(session: { "reader_credentials" => token }).last[:readers].first["last_request_at"]
      assert_nil find(basic: %w[annie wrong]).last[:returned]
    end

    test "a locked-out reader's session stops working" do
      @ann.update_columns(failed_login_count: 50, updated_at: 1.minute.ago)
      old = assert_same_outcome(find(session: { "reader_credentials" => @ann.persistence_token, "reader_credentials_id" => @ann.id }))
      assert_nil old[:returned]
    end

    test "signing a reader in without a password, and signing out" do
      created = [OldReaderSession, ReaderSession].map do |klass|
        outcome { |controller| klass.create!(Reader.find(@ann.id), controller).record.name }
      end
      assert_equal "Ann Smith", assert_same_outcome(created)[:returned]

      signed_in = { session: { "reader_credentials" => @ann.persistence_token, "reader_credentials_id" => @ann.id },
                    cookies: { "reader_credentials" => "#{@ann.persistence_token}::#{@ann.id}" } }
      out = [OldReaderSession, ReaderSession].map do |klass|
        outcome(signed_in) { |controller| klass.find(controller).destroy }
      end
      assert assert_same_find(out), "authlogic's sign-out saved the request time, renewing the token"
      assert_equal [{ "reader_credentials" => "", "reader_credentials_id" => "" }, {}], out.last.values_at(:session, :cookies)
    end
  end
end
