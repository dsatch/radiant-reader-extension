require "rails/test_helper"
require_relative "../support/reader_pages"

module RadiantReader
  # The sign-in, activation and password reset pages, through Radiant, in
  # the Radiant layout the reader.layout setting names. The cases from the
  # old controllers' specs come first. Then each page is rendered twice,
  # with the new ERB views and with copies of the old Haml views, and the
  # two compared.
  class AccountPagesTest < ActionDispatch::IntegrationTest
    include ReaderPages
    include ActiveJob::TestHelper

    # The old specs: reader_sessions has none; these follow the controller.

    test "signing in goes to the dashboard, or back where the reader was going" do
      get "/account/login"
      assert_response :success
      assert_select "form.compact.friendly[action='/account/reader_session'] input[name='reader_session[email]']"

      sign_in
      assert_redirected_to "/account"
      assert_equal "Hello annie. Welcome back", flash[:notice], "by nickname, if there is one"
      assert_equal 1, @ann.reload.login_count
      assert_equal @ann.persistence_token, cookies["reader_credentials"].split("::").first

      reset!
      get "/account/password_reset/new"
      post "/account/reader_session", params: { reader_session: { email: "annie", password: "wrong" } }
      assert_response :success
      assert_select "p.haserror label[for=reader_session_password]"
      assert_select "p.haserror label[for=reader_session_email]", 1, "both fields, as decided"
      assert_select "span.error-with-field > input#reader_session_password", 1, "Radiant marks the field, as Radiant 1 did"
      assert_select "span.error-with-field > input#reader_session_email", 1, "both fields, as decided"
      assert_equal 1, @ann.reload.failed_login_count
    end

    test "a reader in a group with a home page goes there after signing in" do
      home = Page.create!(title: "Waikato", slug: "waikato", breadcrumb: "Waikato", status_id: 100,
                          parent: Page.create!(title: "Home", slug: "/", breadcrumb: "Home", status_id: 100))
      group = Group.create!(name: "Waikato", homepage: home)
      group.admit(@ann)
      sign_in
      assert_redirected_to "/waikato/"
    end

    test "the sign-in page sends a signed-in reader on, and signing out goes back to it" do
      sign_in
      get "/account/login"
      assert_redirected_to "/account"
      assert_equal "You're already logged in!", cookies["error"]
      get "/account/logout"
      assert_redirected_to "/account/login"
      assert_empty cookies["reader_credentials"].to_s
      get "/account/login"
      assert_response :success
    end

    test "signing out when already signed out doesn't sign the reader out the next time" do
      get "/account/logout"
      assert_redirected_to "/account/login"
      sign_in
      assert_redirected_to "/account"
      get "/account"
      assert_response :success
    end

    test "a reader not yet activated is sent to activate" do
      sign_in("bo@example.nz", "Kauri88")
      get "/account/login"
      assert_redirected_to "/account/reader_activation"
      get "/account/reader_session"
      assert_redirected_to "/account/reader_activation"
    end

    test "signing in shows the old clear password only until the first sign-in" do
      @ann.update_columns(clear_password: "Pinewood7")
      sign_in
      assert_equal "", @ann.reload.clear_password
    end

    test "an admin user is signed in as their reader, and signing out signs them out of Radiant too" do
      user = User.create!(name: "Ed Min", email: "ed@example.nz", login: "edmin", password: "Rimu-2026", password_confirmation: "Rimu-2026")
      post "/admin/login", params: { username_or_email: "edmin", password: "Rimu-2026" }
      get "/account/reader_session"
      assert_redirected_to "/account"
      reader = Reader.find_by(user_id: user.id)
      assert reader.activated?
      get "/account/logout"
      get "/admin/pages"
      assert_redirected_to "/admin/login"
    end

    # reader_activations_controller_spec.rb

    test "a correct activation activates the reader and goes to the dashboard" do
      get "/account/activate/#{@bo.id}/#{@bo.perishable_token}"
      assert @bo.reload.activated?
      assert_in_delta Time.now.utc, @bo.activated_at, 60
      assert_redirected_to "/account"
      assert_equal ["Welcome"], ActionMailer::Base.deliveries.map(&:subject)
      get "/account/reader_session"
      assert_redirected_to "/account", "and signs the reader in"
    end

    test "activating goes to the account page, whatever home page the reader's groups have" do
      @bo.groups << Group.create!(name: "Newsletter", homepage: ::Page.create!(title: "News", slug: "/", breadcrumb: "News", status_id: 100))
      refute_nil @bo.reload.home_url
      2.times do
        get "/account/activate/#{@bo.id}/#{@bo.reload.perishable_token}"
        assert_redirected_to "/account"
      end
    end

    test "an incorrect activation shows the activation page without a flash" do
      put "/account/activate/#{@bo.id}/down%20perishcope"
      assert_response :success
      assert_select "p.errornotice", /something was wrong in that link/
      assert_nil flash[:error]
      refute @bo.reload.activated?
    end

    test "an activated reader's link goes back to their welcome page" do
      get "/account/activate/#{@ann.id}/anything"
      assert_response :success, "a wrong code shows the activation page"
      get "/account/activate/#{@ann.id}/#{@ann.reload.perishable_token}"
      assert_redirected_to "/account"
      assert_match "already active", flash[:notice]
    end

    test "asking for the activation message again sends it to the signed-in reader" do
      sign_in("bo@example.nz", "Kauri88")
      get "/account/reader_activation/new"
      assert_response :success
      assert_equal ["Activation"], ActionMailer::Base.deliveries.map(&:subject)
    end

    test "a reader with no name can still set a new password" do
      @ann.update_columns(name: nil, forename: nil, surname: nil, nickname: nil)
      get "/account/repassword/#{@ann.id}/#{@ann.reload.perishable_token}"
      assert_response :success
      assert_select ".introduction strong", "Hello!"
    end

    # password_resets_controller_spec.rb

    test "a forgotten password asks for an email address" do
      get "/account/password_reset/new"
      assert_response :success
      assert_select "form[action='/account/password_reset'] input[name=email]"
    end

    # The page is the same for every address (Dean, 30 Dec 2026).
    test "asking for a new password says the same whoever's address it is, and sends the right message" do
      pages = { "Ann@Example.nz" => ["Password reset"], "bo@example.nz" => ["Activation"], "abinormal@example.nz" => [] }.map do |email, sent|
        ActionMailer::Base.deliveries.clear
        perform_enqueued_jobs { post "/account/password_reset", params: { email: } }
        assert_response :success
        assert_equal sent, ActionMailer::Base.deliveries.map(&:subject), email
        assert_select "#body", /If we have an account for #{email}/
        canonical(response.body).gsub(email, "ADDRESS")
      end
      assert_equal 1, pages.uniq.size
    end

    test "something that isn't an address is asked for again" do
      ["", "ann", nil].each do |email|
        post "/account/password_reset", params: { email: }
        assert_response :unprocessable_entity
        assert_select "p.haserror", /enter your email address/
      end
      assert_enqueued_jobs 0
    end

    test "only so many new passwords can be asked for in an hour" do
      5.times { post "/account/password_reset", params: { email: "ann@example.nz" } }
      assert_response :success
      post "/account/password_reset", params: { email: " ANN@example.nz" }
      assert_response :too_many_requests
      assert_enqueued_jobs 5
    end

    test "somebody locked out can set a new password, and is signed in" do
      @ann.update_columns(failed_login_count: 50, updated_at: 1.minute.ago)
      put "/account/password_reset", params: { id: @ann.id, confirmation_code: @ann.perishable_token,
                                              reader: { password: "testify1", password_confirmation: "testify1" } }
      assert_redirected_to "/account"
    end

    test "an emailed reset leaves an admin user's password as it was, and so does changing the reader's afterwards" do
      user = User.create!(name: "Ed Min", email: "ed@example.nz", login: "edmin", password: "Rimu-2026", password_confirmation: "Rimu-2026")
      reader = Reader.for_user(user)
      put "/account/password_reset", params: { id: reader.id, confirmation_code: reader.perishable_token,
                                              reader: { password: "testify1", password_confirmation: "testify1" } }
      assert_redirected_to "/account"
      assert reader.reload.valid_password?("testify1")
      assert user.reload.authenticate("Rimu-2026")

      change = lambda do |current, new|
        put "/directory/readers/#{reader.id}", params: { reader: { email: reader.email, current_password: current, password: new, password_confirmation: new } }
        assert_redirected_to "/account"
        assert reader.reload.valid_password?(new)
      end
      change.("testify1", "testify2")
      assert user.reload.authenticate("Rimu-2026")

      # Changed in Radiant, both are the same again, and stay so.
      user.reload.update!(password: "Totara-26", password_confirmation: "Totara-26")
      assert reader.reload.valid_password?("Totara-26")
      sign_in reader.email, "Totara-26" # the change signed them out
      change.("Totara-26", "testify3")
      assert user.reload.authenticate("testify3")
    end

    test "the right code shows the new password form; a wrong one is an error" do
      get "/account/repassword/#{@ann.id}/#{@ann.perishable_token}"
      assert_response :success
      assert_nil flash[:error]
      assert_select "input[name='reader[password]']"
      get "/account/repassword/#{@ann.id}/anyoldstringwillnotdo"
      assert_response :success
      refute_empty flash[:error]
      assert_select "input[name=confirmation_code][value='']"
    end

    test "the person part shows the reader's initials, linked to their page, where the Gravatar was" do
      get "/account/repassword/#{@ann.id}/#{@ann.perishable_token}"
      assert_select "#person div.speaker a[href='http://www.example.com/directory/readers/#{@ann.id}'] " \
                    "span.photo.initials.offset[title=annie]", "AS"
      assert_select "#person span.photo[style='width:40px;height:40px;line-height:40px']"
      Radiant::Config["reader.gravatar_size"] = 64
      get "/account/repassword/#{@ann.id}/#{@ann.perishable_token}"
      assert_select "#person span.photo[style*='width:64px']"
      refute_match "gravatar", response.body
    end

    test "a reset link still works after the reader browses while signed in" do
      sign_in
      code = @ann.reload.perishable_token
      3.times { get "/account/reader_activation" }
      put "/account/password_reset", params: { id: @ann.id, confirmation_code: code,
                                              reader: { password: "testify1", password_confirmation: "testify1" } }
      assert @ann.reload.valid_password?("testify1")
    end

    test "a new password with the right code is set and signs the reader in" do
      put "/account/password_reset", params: { id: @ann.id, confirmation_code: @ann.perishable_token,
                                              reader: { password: "testify1", password_confirmation: "testify1" } }
      assert @ann.reload.valid_password?("testify1")
      assert_redirected_to "/account"
      get "/account/reader_session"
      assert_redirected_to "/account"
    end

    test "a new password not confirmed, or with the wrong code, is an error and changes nothing" do
      put "/account/password_reset", params: { id: @ann.id, confirmation_code: @ann.perishable_token,
                                              reader: { password: "testify1", password_confirmation: "testy" } }
      assert_response :success
      refute_empty flash[:error]
      assert_select "input[name='reader[password_confirmation]']"
      put "/account/password_reset", params: { id: @ann.id, confirmation_code: "dingbat",
                                              reader: { password: "testify1", password_confirmation: "testify1" } }
      assert_response :success
      refute_empty flash[:error]
      refute @ann.reload.valid_password?("testify1")
    end

    test "a signed-in reader can't use a reset link" do
      sign_in
      get "/account/repassword/#{@ann.id}/#{@ann.reload.perishable_token}"
      assert_response :success
      assert_equal "You're already logged in!", flash[:error]
    end

    # The four fixes Dean decided on 19 December 2026.

    test "a wrong password and an unknown reader get the same message, with the forgotten-password link" do
      messages = [%w[annie wrong], %w[nobody Pinewood7]].map do |email, password|
        post "/account/reader_session", params: { reader_session: { email:, password: } }
        assert_response :success
        assert_select "form p.haserror a[href$='/account/password_reset/new']"
        refute_match "This is not recognised", response.body
        [css_select("form p.haserror:not(:has(label))").map { _1.text.squish },
         css_select("form p.haserror label").map { _1["for"] }]
      end
      assert_equal [%w[reader_session_email reader_session_password]] * 2, messages.map(&:last), "both fields, both times"
      assert_equal 2, css_select("span.error-with-field > input").size
      assert_equal ["Sorry: we don't recognise that combination of username and password."] * 2,
                   css_select("span.error-with-field span.error").map(&:text), "the same beside each field"
      messages = messages.map(&:first)
      assert_equal [["Sorry: we don't recognise that combination of username and password. Forgotten your password? Email me a code"]] * 2, messages
    end

    test "missing details and the lockout say so" do
      {
        ["", ""] => "Please enter your email address and password",
        ["", "x"] => "Please enter your email address or nickname",
        ["annie", ""] => "Please enter your password"
      }.each do |(email, password), message|
        post "/account/reader_session", params: { reader_session: { email:, password: } }
        assert_select "form p.haserror.message", text: message
      end
      @ann.update_columns(failed_login_count: 50, updated_at: 1.minute.ago)
      sign_in
      assert_select "form p.haserror.message", text: /Consecutive failed logins limit exceeded/
      refute_match "don't recognise", response.body
    end

    test "the signed-out greeting is the locale's, with the register link only when registration is on" do
      Radiant::Config["reader.allow_registration?"] = false
      get "/account/login"
      assert_select "#controls", text: "Welcome! To take part, please log in."
      assert_select "#controls a", 1
      Radiant::Config["reader.allow_registration?"] = true
      get "/account/login"
      assert_select "#controls", text: "Welcome! To take part, please log in or register."
      assert_select "#controls a[href='http://www.example.com/account/register']", "register"
      refute_match "translation missing", response.body
    end

    test "an admin's reader is signed in once, not again on every page" do
      User.create!(name: "Ed Min", email: "ed@example.nz", login: "edmin", password: "Rimu-2026", password_confirmation: "Rimu-2026")
      post "/admin/login", params: { username_or_email: "edmin", password: "Rimu-2026" }
      get "/account/reader_activation"
      reader = Reader.find_by(email: "ed@example.nz")
      signed_in_at = reader.current_login_at
      travel 1.minute do
        3.times { get "/account/reader_activation" }
      end
      token = reader.reload.perishable_token
      assert_equal [1, signed_in_at], [reader.login_count, reader.current_login_at]
      get "/account/reader_activation"
      assert_equal token, reader.reload.perishable_token, "browsing leaves the emailed links' token alone"
      sign_in # another reader signs in, in the same browser
      get "/account/reader_activation"
      assert_equal 2, reader.reload.login_count, "the admin's own reader takes over again, as before"
    end

    test "the sign-in cookie is hidden from scripts, same-site, and HTTPS-only over HTTPS" do
      cookie = -> { Array(response.headers["Set-Cookie"]).flat_map { _1.split("\n") }.find { _1.start_with?("reader_credentials=") }.downcase }
      sign_in
      assert_includes cookie.(), "httponly"
      assert_includes cookie.(), "samesite=lax"
      refute_includes cookie.(), "secure"
      reset!
      https!
      sign_in
      assert_includes cookie.(), "secure"
    end

    # Pages that need a reader send others to sign in, and come back after.
    # Signing out doesn't, as they'd be signed out again (Dean, 26 Dec 2026).
    test "a page that needs a reader is returned to after signing in, but not signing out" do
      get "/account/reader_session", headers: { "Accept" => "text/html" }
      assert_redirected_to "/account/login"
      get "/account/edit_profile"
      assert_redirected_to "/account/login"
      assert_equal "Please log in", flash[:notice]
      delete "/account/reader_session"
      assert_redirected_to "/account/login"
      sign_in
      assert_redirected_to "/account/edit_profile"
    end

    PAGES = {
      "sign-in page" => -> { get "/account/login" },
      "sign-in page with registration" => lambda {
        Radiant::Config["reader.allow_registration?"] = true
        Radiant::Config["reader.help_url"] = "/help"
        get "/account/login"
      },
      "wrong password" => -> { post "/account/reader_session", params: { reader_session: { email: "annie", password: "x" } } },
      "blank sign-in" => -> { post "/account/reader_session", params: { reader_session: { email: "", password: "" } } },
      "unknown reader" => -> { post "/account/reader_session", params: { reader_session: { email: "nobody", password: "x" } } },
      "locked out" => lambda {
        @ann.update_columns(failed_login_count: 50, updated_at: 1.minute.ago)
        sign_in
      },
      "sign-in needed" => -> { delete "/account/reader_session" and follow_redirect! },
      # Rails 8 answers JavaScript only to the page's own scripts.
      "inline sign-in" => -> { get "/account/reader_session.js", xhr: true },
      "inline controls" => -> { sign_in and get "/account/reader_session.js", xhr: true },
      "inline sign-in form" => lambda {
        post "/account/reader_session.js", params: { reader_session: { email: "annie", password: "x" } }, xhr: true
      },
      "activation page" => -> { get "/account/reader_activation" },
      "wrong activation" => -> { get "/account/activate/#{@bo.id}/nope" },
      "activation resent" => -> { sign_in("bo@example.nz", "Kauri88") and get "/account/reader_activation/new" },
      "activated" => -> { sign_in and get "/account/reader_activation" },
      "activated, with a page to go back to" => lambda {
        sign_in
        get "/account/logout" # signing out needs a reader, and keeps the address
        sign_in
        get "/account/reader_activation"
      },
      "forgotten password" => -> { get "/account/password_reset/new" },
      "forgotten password, signed in" => -> { sign_in and get "/account/password_reset/new" },
      "new password form" => -> { get "/account/repassword/#{@ann.id}/#{@ann.perishable_token}" },
      "code form" => -> { get "/account/repassword/#{@ann.id}/nope" },
      "reset link while signed in" => -> { sign_in and get "/account/repassword/#{@ann.id}/#{@ann.reload.perishable_token}" },
      "passwords don't match" => lambda {
        put "/account/password_reset", params: { id: @ann.id, confirmation_code: @ann.perishable_token,
                                                reader: { password: "testify1", password_confirmation: "testy" } }
      },
      "password too short" => lambda {
        put "/account/password_reset", params: { id: @ann.id, confirmation_code: @ann.perishable_token,
                                                reader: { password: "abc", password_confirmation: "abc" } }
      },
      "wrong code on the new password" => lambda {
        put "/account/password_reset", params: { id: @ann.id, confirmation_code: "x", reader: { password: "testify1" } }
      },
      "an admin's reader" => lambda {
        User.create!(name: "Ed Min", email: "ed@example.nz", login: "edmin", password: "Rimu-2026", password_confirmation: "Rimu-2026")
        post "/admin/login", params: { username_or_email: "edmin", password: "Rimu-2026" }
        get "/account/reader_activation"
      }
    }.freeze

    # Pages that now show a message the old ones didn't (fix 1).
    WITH_MESSAGES = ["blank sign-in", "locked out"].freeze

    PAGES.each do |name, requests|
      test "the #{name} matches the old views" do
        Radiant::Config["reader.sign_in_codes?"] = false # new since; tested in sign_in_codes_test.rb
        new, old = both_ways(without_messages: WITH_MESSAGES.include?(name), &requests)
        assert_same_page old, new
        assert_match(/\S/, new.last)
      end
    end
  end
end
