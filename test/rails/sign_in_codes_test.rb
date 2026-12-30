require "rails/test_helper"
require_relative "../support/reader_pages"

module RadiantReader
  # Signing in with a code sent by email (Dean, 30 Dec 2026).
  class SignInCodesTest < ActionDispatch::IntegrationTest
    include ReaderPages
    include ActiveJob::TestHelper

    PAGE = "/account/sign_in_code".freeze

    def ask(email = "ann@example.nz", **options)
      perform_enqueued_jobs { post PAGE, params: { email: }, **options }
    end

    def emailed_code = ActionMailer::Base.deliveries.last.body.to_s[/<strong>(\d{3} \d{3})</, 1]
    def enter(code, **params) = put(PAGE, params: { sign_in_code: code, **params })
    def wrong_code = emailed_code.tr("0-9", "1-90")
    def signed_in? = (get("/account/reader_session") and response.location.end_with?("/account"))

    test "from the sign-in page to the account" do
      get "/account/login"
      assert_select "form[action='/account/reader_session'] input[type=submit][name=email_code][value='Email me a code']"
      assert_equal "Log in", css_select("form[action='/account/reader_session'] [type=submit]").first["value"], "Enter still logs in"
      post "/account/reader_session", params: { email_code: "Email me a code", reader_session: { email: "ann@example.nz", password: "" } }
      assert_redirected_to "#{PAGE}/new"
      follow_redirect!
      assert_select "form[action='#{PAGE}'] input[name=email][value='ann@example.nz']"

      ask
      assert_redirected_to PAGE
      follow_redirect!
      assert_select "#body", /If we have an account for ann@example.nz/
      assert_select "input[name=sign_in_code][inputmode=numeric][autocomplete=one-time-code]"
      enter emailed_code
      assert_redirected_to "/account"
      assert_match "Hello annie. Welcome back", flash[:notice]
      assert signed_in?
      assert_equal 1, @ann.reload.login_count
    end

    test "the email" do
      Radiant::Config["email.prefix"] = "[Trees] "
      @ann.update_columns(nickname: "<b>Ann</b><r:title />")
      ask
      email = ActionMailer::Base.deliveries.last
      assert_equal [["ann@example.nz"], "[Trees] Your sign-in code for Tree Growers", ["office@example.nz"]],
                   [email.to, email.subject, email.from]
      body = email.body.to_s
      assert_match(/Your code is <strong>\d{3} \d{3}<\/strong>/, body)
      assert_match "It works once, for the next 15 minutes.", body
      assert_match "Hello &lt;b&gt;Ann&lt;/b&gt;&lt;r:title /&gt;,", body
      refute_match(/translation missing/i, body)

      Radiant::Config["site.name"] = nil
      ask
      assert_equal "[Trees] Your sign-in code for Tree Growers", ActionMailer::Base.deliveries.last.subject
      Radiant::Config["email.name"] = "office@example.nz"
      ask
      assert_equal "[Trees] Your sign-in code", ActionMailer::Base.deliveries.last.subject
    end

    test "the code works with or without its space, whatever the address's capitals, and only once" do
      ask " ANN@Example.nz "
      code = emailed_code
      enter code.delete(" ")
      assert_redirected_to "/account"
      get "/account/logout"
      enter code
      assert_response :unprocessable_entity
      assert_select "p.haserror", /run out/
      refute signed_in?
    end

    test "a code runs out after 15 minutes" do
      ask
      travel(16.minutes) { enter emailed_code }
      assert_select "p.haserror", /run out/
      refute signed_in?
    end

    test "five wrong tries end a code" do
      ask
      4.times do
        enter wrong_code
        assert_response :unprocessable_entity
        assert_select "p.haserror", /isn't the code/
      end
      enter wrong_code
      assert_select "p.haserror", /run out/
      enter emailed_code
      refute signed_in?
    end

    test "the right code on the fifth try works" do
      ask
      4.times { enter wrong_code }
      enter emailed_code
      assert signed_in?
    end

    test "a code works only in the browser that asked" do
      ask
      open_session do |other|
        other.put PAGE, params: { sign_in_code: emailed_code }
        assert_equal 422, other.response.status
        other.post PAGE, params: { email: "ann@example.nz" } # asks for one of its own
        other.put PAGE, params: { sign_in_code: emailed_code }
        assert_equal 422, other.response.status
      end
      enter emailed_code
      assert signed_in?
    end

    test "asking again leaves only the newest code working" do
      ask
      first = emailed_code
      ask
      enter first unless first == emailed_code
      assert_select "p.haserror", /use the newest/
      enter emailed_code
      assert signed_in?
    end

    test "an address with no account gets the same pages, and no email" do
      pages = %w[ann@example.nz nobody@example.nz].map do |email|
        reset!
        seen = []
        ask email
        seen << [response.status, response.location]
        get PAGE
        seen << response.body
        5.times do
          enter "12345x"
          seen << response.status << response.body
        end
        seen.map { _1.is_a?(String) ? canonical(_1).gsub(email, "ADDRESS") : _1 }
      end
      assert_equal pages.first, pages.last
      assert_equal ["ann@example.nz"], ActionMailer::Base.deliveries.flat_map(&:to)
    end

    test "blank and strange answers" do
      put PAGE, params: { sign_in_code: "123456" }
      assert_response :unprocessable_entity
      get PAGE
      assert_redirected_to "#{PAGE}/new"
      ["", "annie", nil, { a: "b" }].each do |email|
        ask email
        assert_response :unprocessable_entity
      end
      assert_equal 0, EmailRequest.count
      ask "nobody@example.nz"
      [nil, "", "  ", { a: "b" }, ["1"]].each { enter _1 }
      refute signed_in?
    end

    test "five codes an hour for an address, and twenty for a connection" do
      5.times { ask }
      ask "Ann@example.nz"
      assert_response :too_many_requests
      assert_select "p.haserror", /too many emails/
      assert_equal 5, ActionMailer::Base.deliveries.size
      15.times { |i| ask "person#{i}@example.nz" }
      assert_response :redirect
      ask "bo@example.nz"
      assert_response :too_many_requests
      ask "bo@example.nz", env: { "REMOTE_ADDR" => "203.0.113.9" }
      assert_response :redirect
      travel(61.minutes) { ask }
      assert_response :redirect
      assert_equal 1, EmailRequest.count, "old ones are deleted"
    end

    test "nothing readable is kept" do
      ask
      kept = EmailRequest.last.attributes.values.join(" ")
      refute_match(/ann@|127\.0\.0\.1/, kept)
      refute_includes kept, emailed_code.delete(" ")
      refute_includes kept, session[:sign_in_key]
      filtered = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
                                               .filter("sign_in_code" => "123456", "password" => "x", "confirmation_code" => "y", "email" => "z")
      assert_equal %w[[FILTERED] [FILTERED] [FILTERED] z], filtered.values
    end

    test "a reader who hasn't confirmed their address has, and is welcomed" do
      ask "bo@example.nz"
      enter emailed_code
      assert_redirected_to "/account"
      assert_equal "Thank you. Your email address is confirmed and your account is active.", flash[:notice]
      assert @bo.reload.activated?
      assert_equal "Welcome", ActionMailer::Base.deliveries.last.subject
      assert signed_in?
    end

    test "somebody locked out by wrong passwords can use a code" do
      @ann.update_columns(failed_login_count: 50, updated_at: 1.minute.ago)
      ask
      enter emailed_code
      assert signed_in?
      assert_equal 0, @ann.reload.failed_login_count
    end

    test "remember me lasts as it does with a password" do
      cookie = -> { Array(response.headers["Set-Cookie"]).flat_map { _1.split("\n") }.find { _1.start_with?("reader_credentials=") } }
      ask
      enter emailed_code
      refute_match(/expires=/i, cookie.())
      get "/account/logout"
      ask
      enter emailed_code, remember_me: "1"
      assert_in_delta 3.months.from_now, Time.parse(cookie.()[/expires=([^;]+)/i, 1]), 1.day
    end

    test "back to the page they were going to" do
      get "/account/preferences"
      ask
      enter emailed_code
      assert_redirected_to "/account/preferences"
    end

    test "a code never opens Radiant's admin, and changes no password" do
      user = User.create!(name: "Ed Min", email: "ed@example.nz", login: "edmin", password: "Rimu-2026",
                          password_confirmation: "Rimu-2026", admin: true)
      Reader.for_user(user)
      ask "ed@example.nz"
      enter emailed_code
      assert signed_in?
      get "/admin/pages"
      assert_redirected_to "/admin/login"
      assert user.reload.authenticate("Rimu-2026")
    end

    test "a signed-in reader is sent on" do
      sign_in
      ["#{PAGE}/new", PAGE].each do |page|
        get page
        assert_redirected_to "/account"
      end
    end

    test "turned off, there's nothing to see" do
      ask
      Radiant::Config["reader.sign_in_codes?"] = false
      get "/account/login"
      assert_select "input[name=email_code]", 0
      get "#{PAGE}/new"
      assert_redirected_to "/account/login"
      enter emailed_code
      assert_redirected_to "/account/login"
      refute signed_in?
      assert_enqueued_jobs(0) { post PAGE, params: { email: "ann@example.nz" } }
    end

    test "a wrong password offers a code, with the address filled in" do
      sign_in "ann@example.nz", "wrong"
      assert_select "p.haserror a[href$='#{PAGE}/new']", "Email me a code"
      get "#{PAGE}/new"
      assert_select "input[name=email][value='ann@example.nz']"
    end

    test "in Dutch" do
      Radiant::Config["default_locale"] = "nl"
      ask
      assert_equal "Je inlogcode voor Tree Growers", ActionMailer::Base.deliveries.last.subject
    end
  end
end
