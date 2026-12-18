require "rails/test_helper"
require "haml"
require "haml/rails_template"

module RadiantReader
  # The sign-in, activation and password reset pages, through Radiant, in
  # the Radiant layout the reader.layout setting names. The cases from the
  # old controllers' specs come first. Then each page is rendered twice,
  # with the new ERB views and with copies of the old Haml views, and the
  # two compared.
  class AccountPagesTest < ActionDispatch::IntegrationTest
    LAYOUT = <<~RADIUS.freeze
      <div id="page"><h1><r:title /></h1><nav><r:breadcrumbs /></nav>
      <% %w[controls signals welcome person section_navigation introduction body].each do |part| %>
      <div id="<%= part %>"><r:content part="<%= part %>" /></div>
      <% end %>
      </div>
    RADIUS

    setup do
      @show_exceptions = Rails.application.env_config["action_dispatch.show_exceptions"]
      Rails.application.env_config["action_dispatch.show_exceptions"] = :none # errors raise in the tests
      Layout.create!(name: "Reader", content: ERB.new(LAYOUT).result)
      { "reader.layout" => "Reader", "email.name" => "Tree Growers", "email.address" => "office@example.nz", "email.prefix" => nil,
        "email.layout" => nil, "site.name" => "Tree Growers", "site.host" => "trees.example.com" }.each do |key, value|
        Radiant::Config[key] = value
      end
      %w[activation password_reset welcome].each do |function|
        Message.create!(subject: function.humanize, body: "<r:recipient:name />", function_id: function)
      end
      @ann = Reader.create!(name: "Ann Smith", nickname: "annie", email: "ann@example.nz", password: "Pinewood7",
                            password_confirmation: "Pinewood7", activated_at: 1.year.ago)
      @bo = Reader.create!(name: "Bo Li", email: "bo@example.nz", password: "Kauri88", password_confirmation: "Kauri88")
      ActionMailer::Base.deliveries.clear
    end

    teardown { Rails.application.env_config["action_dispatch.show_exceptions"] = @show_exceptions }

    def sign_in(email = "annie", password = "Pinewood7")
      post "/account/reader_session", params: { reader_session: { email:, password: } }
    end

    def signed_in_reader = Reader.current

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
      assert_select ".field_with_errors input#reader_session_password", 1, "Rails marks the field, as Rails 2 did"
      assert_select ".field_with_errors input#reader_session_email", 1, "both fields, as decided"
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
      assert_redirected_to "/directory/profile"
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
      assert_redirected_to "/directory/profile", "and signs the reader in"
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

    # password_resets_controller_spec.rb

    test "a forgotten password asks for an email address" do
      get "/account/password_reset/new"
      assert_response :success
      assert_select "form[action='/account/password_reset'] input[name=email]"
    end

    test "a recognised address gets instructions and the reset message" do
      post "/account/password_reset", params: { email: "ann@example.nz" }
      assert_response :success
      assert_match I18n.t("reader_extension.reset_message_sent"), response.body
      assert_equal ["Password reset"], ActionMailer::Base.deliveries.map(&:subject)
    end

    test "an account not yet activated is sent to the activation page, with the activation message" do
      post "/account/password_reset", params: { email: "bo@example.nz" }
      assert_redirected_to "/account/reader_activation/new"
      assert_equal ["Activation"], ActionMailer::Base.deliveries.map(&:subject)
    end

    test "an address we don't recognise is an error, and sends nothing" do
      post "/account/password_reset", params: { email: "abinormal@example.nz" }
      assert_response :success
      refute_empty flash[:error]
      assert_empty ActionMailer::Base.deliveries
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

    test "no page links to Gravatar: the person part stays empty until readers can upload photos" do
      get "/account/repassword/#{@ann.id}/#{@ann.perishable_token}"
      assert_select "#person", text: ""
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
      assert_redirected_to "/directory/profile"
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
      assert_equal 2, css_select(".field_with_errors input").size
      messages = messages.map(&:first)
      assert_equal [["Sorry: we don't recognise that combination of username and password. Forgotten your password?"]] * 2, messages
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
      assert_select "#controls a[href='http://www.example.com/directory/readers/new']", "register"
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
    test "signing out needs a reader; the sign-in page then returns to it" do
      get "/account/reader_session", headers: { "Accept" => "text/html" }
      assert_redirected_to "/account/login"
      delete "/account/reader_session"
      assert_redirected_to "/account/login"
      assert_equal "Please log in", flash[:notice]
      sign_in
      assert_redirected_to "/account/reader_session"
    end

    # Each page, rendered with the new views and with the old ones.

    OLD_VIEWS = %w[reader_sessions/new.html.haml reader_sessions/_login_form.html.haml
                   reader_activations/show.html.haml reader_activations/_activation_required.haml
                   password_resets/new.html.haml password_resets/create.html.haml password_resets/edit.html.haml
                   accounts/_controls.html.haml accounts/_flasher.html.haml
                   shared/_standard_reader_parts.html.haml shared/not_allowed.html.haml].freeze

    # The old views, changed only where Rails 8 needs it: blocks that make
    # forms are output (=) rather than run (-), errors are read the Rails 8
    # way, and names are given in full for the engine. Haml doesn't escape,
    # as Haml 3 didn't. Two decided changes are made to the copies too, and
    # tested on their own above: the Gravatar in the person part is taken
    # out, and the signed-out greeting uses the locale's text.
    def self.old_views
      @old_views ||= begin
        dir = Dir.mktmpdir("old_reader_views")
        Minitest.after_run { FileUtils.remove_entry(dir) }
        legacy = File.expand_path("../../legacy/app/views", __dir__)
        OLD_VIEWS.each do |view|
          source = File.read(File.join(legacy, view))
                       .gsub("- form_for", "= form_for").gsub("- form_tag", "= form_tag")
                       .gsub(/\.errors\.on\((:\w+)\)/, '.errors[\1].first')
                       .gsub("ReaderSession.new", "RadiantReader::ReaderSession.new(controller)")
                       .gsub("'shared/standard_reader_parts'", "'radiant_reader/shared/standard_reader_parts'")
                       .gsub("'accounts/", "'radiant_reader/accounts/")
                       .gsub("admin_pages_url", "main_app.admin_pages_url")
                       .sub(/^- content_for :person do\n.*?standard_gravatar_for\(@reader\)\n/m, "")
                       .sub("t('reader_extension.navigation.welcome_please_log_in'",
                            "t(Radiant::Config['reader.allow_registration?'] ? 'reader_extension.welcome_please_log_in' : " \
                            "'reader_extension.welcome_please_log_in_only'")
          path = File.join(dir, "radiant_reader", view)
          FileUtils.mkdir_p(File.dirname(path))
          File.write(path, source)
        end
        dir
      end
    end

    def with_old_views
      saved = RadiantReader::ApplicationController._view_paths
      Haml::RailsTemplate.set_options(escape_html: false)
      RadiantReader::ApplicationController.prepend_view_path(self.class.old_views)
      yield
    ensure
      RadiantReader::ApplicationController._view_paths = saved
    end

    # The page as nested tags, attributes sorted, whitespace collapsed,
    # empty class attributes and form tokens left out. Without_messages
    # leaves out the sign-in messages the old page never showed.
    def canonical(html, without_messages: false)
      walk = lambda do |node|
        case node
        when Nokogiri::XML::Text then node.text.squish.presence
        when Nokogiri::XML::Element
          attributes = node.attribute_nodes.map { [_1.name, _1.value] }
                           .reject { |name, value| name == "class" && value.blank? }
                           .map { |name, value| name == "value" && node["name"] == "authenticity_token" ? [name, "-"] : [name, value] }
                           .sort.map { " #{_1}=#{_2.inspect}" }.join
          "<#{node.name}#{attributes}>#{node.children.filter_map(&walk).join(' ')}</#{node.name}>"
        else node.children.filter_map(&walk).join(" ")
        end
      end
      fragment = Nokogiri::HTML.fragment(html)
      if without_messages
        assert fragment.css("form p.haserror.message").any?, "the new page shows a message"
        fragment.css("form p.haserror.message").each(&:remove)
      end
      walk.(fragment)
    end

    # Runs the requests from the same start with each set of views.
    def both_ways(without_messages: false, &requests)
      [false, true].map do |old|
        body = nil
        ActiveRecord::Base.transaction(requires_new: true) do
          reset!
          old ? with_old_views { instance_exec(&requests) } : instance_exec(&requests)
          body = [response.status, canonical(response.body, without_messages: without_messages && !old)]
          raise ActiveRecord::Rollback
        end
        body
      end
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
      "unknown address" => -> { post "/account/password_reset", params: { email: "nobody@example.nz" } },
      "reset sent" => -> { post "/account/password_reset", params: { email: "ann@example.nz" } },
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
        new, old = both_ways(without_messages: WITH_MESSAGES.include?(name), &requests)
        assert_equal old, new
        assert_match(/\S/, new.last)
      end
    end
  end
end
