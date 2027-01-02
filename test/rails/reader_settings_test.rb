require "rails/test_helper"
require_relative "../support/reader_pages"

module RadiantReader
  # The reader's settings page, rendered with the new ERB views and with
  # copies of the old Haml views and compared; the settings' definitions;
  # and their defaults, stored once by a migration where a site doesn't
  # have them, as Dean decided (19 Dec 2026).
  class ReaderSettingsTest < ActionDispatch::IntegrationTest
    include ReaderPages

    setup do
      @admin = User.create!(name: "Admin", login: "admin", email: "admin@example.nz", password: "password",
                            password_confirmation: "password", admin: true)
      User.create!(name: "Editor", login: "editor", email: "editor@example.nz", password: "password",
                   password_confirmation: "password")
      Layout.create!(name: "Email", content: "<r:content />")
      Message.create!(subject: "Your account", body: "Hi", function_id: "invitation", created_by: @admin)
    end

    def admin_sign_in(login = "admin")
      post "/admin/login", params: { username_or_email: login, password: "password" }
      follow_redirect!
    end

    test "the settings page is the same as before" do
      Radiant::Config["reader.directory_visibility"] = "grouped"
      assert_same_page(*both_ways do
        admin_sign_in
        get "/admin/reader_settings"
      end)
      assert_select "#reader_settings span#reader_directory_visibility", "grouped"
      assert_select "#reader_settings span#reader_allow_registration_", "Yes"
      assert_select "#reader_settings span#email_address.uri", "office@example.nz"
      assert_select "#message_settings a[href$=edit]", "Your account"
      assert_select "#message_settings a.create[href=?]", "http://www.example.com/admin/readers/messages/new?function=group_invitation"
      assert_select "#message_settings a.create[href*=group_welcome]", { count: 0 }, "a group's welcome is made from its group"
    end

    test "the invitation, which nothing sends, and a welcome with no group are listed only when there's a message" do
      admin_sign_in
      Message.where(function_id: "invitation").destroy_all
      get "/admin/reader_settings"
      labels = css_select("#message_settings label").map { _1.text.strip }
      assert_equal ["Registration complete", "Group invitation", "Password instructions", "Activation instructions"], labels

      Message.create!(subject: "Stray welcome", body: "Hi", function_id: "group_welcome")
      get "/admin/reader_settings"
      assert_select "#message_settings a[href$=edit]", "Stray welcome"
    end

    test "the edit page is the same as before, with the definitions' boxes and menus" do
      assert_same_page(*both_ways do
        admin_sign_in
        get "/admin/reader_settings/edit"
      end)
      assert_select "form[action='http://www.example.com/admin/reader_settings'] input[name=_method][value=put]"
      assert_select "input[type=checkbox]#reader_allow_registration_[checked]"
      assert_select "select#reader_directory_visibility option[selected]", "private"
      assert_equal %w[public private grouped none], css_select("select#reader_directory_visibility option").map(&:text)
      assert_select "select#reader_layout option", "Email"
      assert_select "select#email_layout option", "Reader"
    end

    # A value outside a menu's choices isn't refused: Radiant 8 never runs a
    # setting's validation (its Config#validate was a Rails 2 callback).
    test "settings are saved" do
      admin_sign_in
      put "/admin/reader_settings", params: { config: { "reader.allow_registration?" => "0", "reader.directory_visibility" => "public",
                                                        "email.prefix" => "[Trees]", "reader.registration_words" => "<p>Join us</p>" } }
      assert_redirected_to "/admin/reader_settings"
      assert_equal false, Radiant::Config["reader.allow_registration?"]
      assert_equal "public", Radiant::Config["reader.directory_visibility"]
      assert_equal "[Trees]", Radiant::Config["email.prefix"]
      get "/admin/reader_settings"
      assert_select "#reader_settings p.ruled span", text: "Join us"
      get "/admin/reader_settings/edit"
      assert_select "textarea[name='config[reader.registration_words]']", text: "<p>Join us</p>"
    end

    test "the registration form's spam filter is on the page" do
      admin_sign_in
      get "/admin/reader_settings/edit", params: { section: "reader" }
      assert_select "input#reader_registration_seconds[value='3']"
      assert_select "input#reader_registrations_per_hour[value='20']"
      put "/admin/reader_settings", params: { section: "reader", config: { "reader.registration_seconds" => "", "reader.registrations_per_hour" => "50" } }
      put "/admin/reader_settings", params: { section: "reader", config: { "reader.registrations_per_hour" => "lots" } }
      assert_response :unprocessable_entity
      assert_match "must be a number", response.body
      get "/admin/reader_settings"
      assert_select "#reader_registration_seconds", ""
      assert_select "#reader_registrations_per_hour", "50"
      assert_no_match(/translation.missing/i, response.body)
    end

    test "what happens to a page whose only group is deleted is a setting, on to begin with" do
      admin_sign_in
      get "/admin/reader_settings/edit", params: { section: "reader" }
      assert_select "#group_settings input[type=checkbox][name='config[reader.unpublish_private_pages?]'][checked]"
      assert_select "#group_settings label", /unpublish private pages if the only group is deleted/i
      put "/admin/reader_settings", params: { section: "reader", config: { "reader.unpublish_private_pages?" => "0" } }
      refute GroupRemoval.unpublish?
      get "/admin/reader_settings/edit", params: { section: "reader" }
      assert_select "#group_settings input[type=checkbox][checked]", 0
      put "/admin/reader_settings", params: { section: "reader", config: { "reader.unpublish_private_pages?" => "1" } }
      assert GroupRemoval.unpublish?
    end

    test "the spam filter's defaults are stored, even if the page was opened first" do
      require Engine.root.join("db/migrate/20261227000003_store_registration_limits")
      keys = StoreRegistrationLimits::LIMITS
      value = -> { Settings::ConfigRow.where(key: keys).order(:key).pluck(:value) }
      Settings::ConfigRow.where(key: keys).delete_all
      admin_sign_in
      get "/admin/reader_settings"
      assert_equal [true, true], value.call.map(&:blank?)
      StoreRegistrationLimits.new.up
      assert_equal %w[3 20], value.call
      Settings::ConfigRow.where(key: keys.last).update_all(value: "50")
      StoreRegistrationLimits.new.up
      assert_equal %w[3 50], value.call
    end

    test "each Edit opens its own section, and saving leaves the rest alone" do
      Radiant::Config["reader.show_dobs?"] = true
      admin_sign_in
      get "/admin/reader_settings"
      assert_select "#reader_settings form[action$='/admin/reader_settings/edit'] input[name=section][value=reader]"
      get "/admin/reader_settings/edit", params: { section: "reader" }
      assert_select "form.reader_settings fieldset", 4
      assert_select "form.reader_settings input[type=hidden][name=section][value=reader]"
      get "/admin/reader_settings/edit", params: { section: "another" }
      assert_select "form.reader_settings fieldset", 0
      put "/admin/reader_settings", params: { section: "another", config: { "email.prefix" => "[Trees]" } }
      assert_redirected_to "/admin/reader_settings"
      assert_equal true, Radiant::Config["reader.show_dobs?"]
    end

    test "only admins see or change the settings" do
      admin_sign_in("editor")
      get "/admin/reader_settings"
      assert_redirected_to "/admin/pages"
      put "/admin/reader_settings", params: { config: { "reader.allow_registration?" => "0" } }
      assert_redirected_to "/admin/pages"
      refute_equal false, Radiant::Config["reader.allow_registration?"]
    end

    test "the definitions are the old ones" do
      definitions = Radiant::Config.definitions
      assert definitions["reader.allow_registration?"].boolean? || "reader.allow_registration?".end_with?("?")
      assert_equal %w[public private grouped none], definitions["reader.directory_visibility"].selection.map(&:last)
      assert_equal "private", definitions["reader.directory_visibility"].default
      refute definitions["reader.layout"].allow_blank
      assert definitions["email.layout"].allow_blank
      assert_equal Layout.all.map(&:name), definitions["reader.layout"].selection.map(&:last)
      assert_equal 24, Settings::DEFINITIONS.size, "the old 17, nicknames, the default country, the registration page's words and limits, sign-in codes, and pages whose group is deleted"
      assert_includes definitions["reader.default_country"].selection.map(&:last), "New Zealand"
    end

    test "the defaults are stored once, where a site doesn't have them" do
      rows = Settings::ConfigRow
      rows.where(key: Settings.defaults.keys + %w[email.name email.layout]).delete_all
      rows.create!(key: "reader.directory_visibility", value: "public")
      rows.create!(key: "reader.show_dobs?", value: "")

      stored = Settings.store_defaults
      assert_equal 16, stored.size, "18 defaults, less the 2 the site has"
      assert_not_includes stored, "reader.directory_visibility"
      assert_equal "public", rows.find_by!(key: "reader.directory_visibility").value, "a site's own value stays"
      assert_equal "", rows.find_by!(key: "reader.show_dobs?").value, "a blank one too"
      assert_equal "true", rows.find_by!(key: "reader.allow_registration?").value
      assert_equal "forename surname email", rows.find_by!(key: "reader.searchable_columns").value
      refute rows.exists?(key: "email.name"), "no default, nothing stored"
      assert_empty Settings.store_defaults, "a second run stores nothing"
    end
  end
end
