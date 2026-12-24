require "rails/test_helper"
require_relative "../support/reader_pages"
require_relative "../legacy/actionpack/mail_to"

module RadiantReader
  # Registration, the dashboard, the account and profile settings, the
  # directory, a reader's page, groups and messages, through Radiant. The
  # old AccountsController spec's cases come first, then the changes Dean
  # decided, then each page rendered with the new views and with copies of
  # the old Haml views, and the two compared.
  class DirectoryPagesTest < ActionDispatch::IntegrationTest
    include ReaderPages

    setup do
      Radiant::Config["reader.allow_registration?"] = true
      @branch = Group.create!(name: "Waikato", public: true, description: "Waikato branch", invitation: "For Waikato growers")
      @council = Group.create!(name: "Council", public: false)
      @branch.admit(@ann)
      @council.admit(@ann)
      # The directory lists only readers marked not disabled: the column
      # has no default, so a reader never saved by an admin isn't listed.
      @ann.update!(disabled: false)
      @bo.update!(activated_at: 1.month.ago, phone: "07 555 0101", post_line1: "2 Totara St", post_city: "Hamilton",
                  post_country: "New Zealand", disabled: false)
      @branch.admit(@bo)
    end

    def register(fields = {}, email: "cy@example.nz")
      get "/account/register"
      field = session[:email_field]
      post "/directory/readers", params: { reader: { forename: "Cy", surname: "Dee", password: "Matai-2026",
                                                     password_confirmation: "Matai-2026", email: "" }.merge(fields),
                                           field => email }
    end

    # accounts_controller_spec.rb

    test "the registration form hides the real email field under a random name kept in the session" do
      get "/account/register"
      assert_response :success
      field = session[:email_field]
      assert_match(/\A[\w-]{20}\z/, field)
      assert_select "form.friendly[action='/directory/readers'] input[name='#{field}']#reader_#{field}"
      assert_select ".innocuous input[name='reader[email]'][value='']", 1, "the spam trap"
    end

    test "a registration that validates creates the reader, signs them in and asks them to activate" do
      Radiant::Config["reader.require_confirmation?"] = true
      register
      reader = Reader.find_by(email: "cy@example.nz")
      assert reader&.persisted?
      assert_equal "Cy Dee", reader.name
      assert_redirected_to "/account/reader_activation"
      assert_equal reader.id.to_s, session["reader_credentials_id"].to_s, "signed in"
      assert_equal "Matai-2026", reader.clear_password, "kept for the welcome message, as before"
      assert reader.inactive?
      assert_equal ["Activation"], ActionMailer::Base.deliveries.map(&:subject)
    end

    test "without confirmation a registration is activated at once" do
      Radiant::Config["reader.require_confirmation?"] = false
      register
      assert Reader.find_by(email: "cy@example.nz").activated?
    end

    test "a registration that doesn't validate shows the form again with its errors" do
      assert_no_difference("Reader.count") { register({ password_confirmation: "other" }) }
      assert_response :success
      assert_select "span.error-with-field > input#reader_password", 1, "the old rules put a confirmation mismatch on the password"
      assert_select "input[name='#{session[:email_field]}'][value='cy@example.nz']", 1, "the email typed is kept"
      assert_nil session["reader_credentials_id"]
    end

    test "a filled-in spam trap is turned away" do
      assert_no_difference("Reader.count") { register({ email: "bot@example.nz" }) }
      assert_response :success
      assert_equal "Please don't fill in the spam trap field", flash[:error]
    end

    test "a registration without the form's email field goes back to the form" do
      post "/directory/readers", params: { reader: { forename: "Cy", surname: "Dee", email: "" } }
      assert_redirected_to "http://www.example.com/directory/readers/new"
      assert_equal "please_use_form", flash[:error]
    end

    test "registration is turned away when it isn't allowed, and when already signed in" do
      Radiant::Config["reader.allow_registration?"] = false
      get "/account/register"
      assert_redirected_to "http://www.example.com/account/login"
      assert_equal "Sorry. This site does not allow visitors to register", flash[:error]
      Radiant::Config["reader.allow_registration?"] = true
      sign_in
      get "/account/register"
      assert_redirected_to "http://www.example.com/directory/readers/#{@ann.id}"
      assert_equal "You're already logged in!", flash[:error]
    end

    test "a signed-in reader sees another reader's page, but edits only their own, and can't remove anyone" do
      Radiant::Config["reader.directory_visibility"] = "public"
      sign_in
      get "/directory/readers/#{@bo.id}"
      assert_response :success
      assert_select "h1", "Bo Li"
      get "/account/preferences", params: { id: @bo.id }
      assert_response :success
      assert_equal "You are not allowed to edit other people's accounts.", flash[:error]
      assert_select "input#reader_email[value='ann@example.nz']"
      delete "/directory/readers/#{@bo.id}"
      assert_redirected_to "/admin/readers"
      assert Reader.exists?(@bo.id)
    end

    test "a visitor is asked to sign in to see a reader's page" do
      get "/directory/readers/#{@bo.id}"
      assert_redirected_to "http://www.example.com/account/login"
    end

    test "an update that validates goes to the dashboard; one that doesn't shows the form again" do
      sign_in
      put "/directory/readers/#{@ann.id}", params: { reader: { forename: "Anne" } }
      assert_redirected_to "http://www.example.com/account"
      assert_equal ["Anne Smith", "Your account has been updated"], [@ann.reload.name, flash[:notice]]
      put "/directory/readers/#{@ann.id}", params: { reader: { nickname: "" }.merge(email: "") }
      assert_response :success
      assert_select "p.has_error"
    end

    # The changes Dean decided on 19 December 2026.

    test "the forms take only their own fields" do
      sign_in
      user = User.create!(name: "Ed Min", email: "ed@example.nz", login: "edmin", password: "Rimu-2026", password_confirmation: "Rimu-2026")
      put "/directory/readers/#{@ann.id}", params: { reader: { phone: "07 111", disabled: true, activated_at: nil,
                                                               user_id: user.id, description: "<b>me</b>", honorific: "Dr" } }
      @ann.reload
      assert_equal ["07 111", false, true, nil, nil, nil], [@ann.phone, !!@ann.disabled, @ann.activated?, @ann.user_id,
                                                           @ann.description, @ann.honorific]
      %w[reader.show_descriptions? reader.show_honorifics?].each { Radiant::Config[_1] = true }
      put "/directory/readers/#{@ann.id}", params: { reader: { description: "Grows rimu", honorific: "Dr" } }
      assert_equal ["Grows rimu", "Dr"], [@ann.reload.description, @ann.honorific], "fields the settings switch on"

      reset!
      Radiant::Config["reader.require_confirmation?"] = true
      register({ disabled: true, activated_at: 1.year.ago }, email: "dee@example.nz")
      dee = Reader.find_by(email: "dee@example.nz")
      assert_equal [false, true], [!!dee.disabled, dee.inactive?]
    end

    test "another gem can add its own form fields" do
      Accounts.add_form_fields(:honorific)
      sign_in
      put "/directory/readers/#{@ann.id}", params: { reader: { honorific: "Dr" } }
      assert_equal "Dr", @ann.reload.honorific
    ensure
      Accounts.extra_form_fields.delete("honorific")
    end

    test "changing the email address or password needs the current password" do
      sign_in
      get "/account/preferences"
      assert_select "input[type=password][name='reader[current_password]']#reader_current_password"
      [{ email: "new@example.nz" }, { password: "Totara-99", password_confirmation: "Totara-99" }].each do |change|
        [nil, "wrong"].each do |current|
          put "/directory/readers/#{@ann.id}", params: { reader: change.merge(current_password: current) }
          assert_response :success
          assert_equal "Sorry. Wrong password.", flash[:error]
          assert_select "p.haserror input#reader_current_password"
          assert_select "input#reader_email[value='#{change[:email] || 'ann@example.nz'}']", 1, "the form keeps what was typed"
          assert_equal "ann@example.nz", @ann.reload.email
          assert @ann.valid_password?("Pinewood7")
        end
      end
      put "/directory/readers/#{@ann.id}", params: { reader: { email: "new@example.nz", current_password: "Pinewood7" } }
      assert_redirected_to "http://www.example.com/account"
      assert_equal "new@example.nz", @ann.reload.email
      put "/directory/readers/#{@ann.id}", params: { reader: { email: "new@example.nz", phone: "07 222" } }
      assert_redirected_to "http://www.example.com/account", "the same address, and other fields, need no password"
      put "/directory/readers/#{@ann.id}", params: { reader: { password: "Totara-99", password_confirmation: "Totara-99",
                                                               current_password: "Pinewood7" } }
      assert @ann.reload.valid_password?("Totara-99")
    end

    test "subscription boxes change only the public groups, and refuse others" do
      Radiant::AdminUI.instance.account.edit.add(:form, "edit_groups", before: "buttons")
      sign_in
      get "/account/preferences"
      assert_select "input[type=checkbox][name='reader[group_ids][]'][value='#{@branch.id}'][checked]"
      assert_select "input[type=checkbox][value='#{@council.id}']", 0
      put "/directory/readers/#{@ann.id}", params: { reader: { group_ids: [""] } }
      assert_equal [@council], @ann.reload.groups.to_a, "unticking leaves the private group"
      put "/directory/readers/#{@ann.id}", params: { reader: { group_ids: ["", @branch.id.to_s] } }
      assert_equal [@branch, @council].sort_by(&:id), @ann.reload.groups.sort_by(&:id)
      put "/directory/readers/#{@ann.id}", params: { reader: { group_ids: [@council.id.to_s] } }
      assert_select "p.exception", "One of those groups is not public and does not accept subscriptions."
      assert_equal [@branch, @council].sort_by(&:id), @ann.reload.groups.sort_by(&:id)
    ensure
      Radiant::AdminUI.instance.account.edit.form.delete("edit_groups")
    end

    test "private and grouped directories work" do
      sign_in
      { "private" => "people", "grouped" => "All your group members" }.each do |visibility, heading|
        Radiant::Config["reader.directory_visibility"] = visibility
        get "/directory"
        assert_response :success
        assert_select ".groups h2", "Your groups"
        assert_select ".groups .group h3 a", 2
        assert_select ".readers h2", heading
        assert_select ".readers tr.reader td.name h3 a", minimum: 1
      end
    end

    test "the old site's labels and validation messages are used, in English and Dutch" do
      reader = Reader.new(email: "not an address")
      reader.valid?
      assert_equal ["this doesn't look like an email address"], reader.errors[:email]
      assert_equal ["please enter a name"], reader.errors[:name]
      assert_equal ["Home phone", "Subgroup of"], [Reader.human_attribute_name(:phone), Group.human_attribute_name(:parent_id)]
      I18n.with_locale(:nl) { assert_equal "Bijnaam", Reader.human_attribute_name(:nickname) }
    end

    test "vCards are gone" do
      sign_in
      assert_raises(ActionController::UnknownFormat) { get "/directory/readers/#{@bo.id}.vcard" }
      assert_raises(ActionController::UnknownFormat) { get "/directory/readers.vcard" }
      Radiant::Config["reader.directory_visibility"] = "public"
      get "/directory"
      refute_match "vcard", response.body
    end

    test "what readers typed is escaped" do
      @bo.update!(forename: "<b>Bo</b>", phone: "<script>x</script>")
      Radiant::Config["reader.directory_visibility"] = "public"
      Radiant::Config["reader.share_details?"] = true
      sign_in
      get "/directory"
      assert_select "td.name h3 a", "<b>Bo</b> Li"
      assert_select "td.phone p", "<script>x</script>"
      refute_match "<script>x", response.body
      get "/directory/readers/#{@bo.id}"
      assert_select "#page h1", "<b>Bo</b> Li"
      @ann.update!(nickname: "<i>annie</i>")
      get "/account"
      assert_select "#body p strong", "Hello <i>annie</i>."
    end

    test "a reader's description keeps Textile and the GENEROUS tags, and nothing else" do
      Radiant::Config["reader.show_descriptions?"] = true
      Radiant::Config["reader.directory_visibility"] = "public"
      @bo.update!(description: "Grows *rimu* and <a href=\"javascript:x\" onclick=\"y\">totara</a> <img src=\"/i.png\" alt=\"t\">")
      sign_in
      get "/directory/readers/#{@bo.id}"
      assert_select "#body p strong", "rimu"
      assert_select "#body a:not([href])", "totara"
      assert_select "#body img[src='/i.png'][alt=t]"
      assert_select "#body [onclick], #body a[href^=javascript]", 0
    end

    test "a description shows once, and Edit profile only on the reader's own page" do
      Radiant::Config["reader.show_descriptions?"] = true
      Radiant::Config["reader.directory_visibility"] = "public"
      [@ann, @bo].each { _1.update!(description: "Grows rimu") }
      get "/directory/readers/#{@bo.id}"
      assert_empty css_select("#introduction a"), "a visitor"
      sign_in
      { @bo => false, @ann => true }.each do |reader, own|
        get "/directory/readers/#{reader.id}"
        assert_equal 1, response.body.scan("Grows rimu").size
        assert_equal own, css_select("a[href$='/account/edit_profile']").any?, reader.name
        assert_equal own, css_select("#introduction a").any?, reader.name
      end
    end

    test "readers' email addresses are hidden from harvesters as Rails 2's hex mail_to did" do
      old = Object.new.extend(OldMailTo)
      view = ActionController::Base.new.view_context.extend(ReaderHelper)
      ["ann@example.nz", "o'neil+trees@sub.example.co.nz", "bo_li-2@x.io"].each do |address|
        [" at ", "@"].each do |at|
          expected = old.mail_to(address, nil, encode: "hex", replace_at: at, "class" => "mailto")
          got = view.rails2_mail_to(address, nil, encode: "hex", replace_at: at, class: "mailto")
          assert_equal canonical(expected), canonical(got), "#{address} #{at.inspect}"
        end
      end
    end

    test "the person part, the directory and the member list show initials" do
      Radiant::Config["reader.directory_visibility"] = "public"
      sign_in
      get "/directory"
      assert_select "tr.reader td.photo a span.photo.initials[style*='width:18px']", "BL"
      get "/directory/readers/#{@bo.id}"
      assert_select "#person span.photo.initials", "BL"
      get "/directory/groups/#{@branch.id}"
      assert_select "tr.reader td.photo span.photo", %w[AS BL].to_set.size
    end

    # Each page, rendered with the new views and with the old ones.

    PAGES = {
      "registration form" => -> { get "/account/register" },
      "failed registration" => -> { register({ password_confirmation: "nope" }) },
      "dashboard" => lambda {
        Radiant::Config["reader.share_details?"] = true
        sign_in
        get "/account"
      },
      "dashboard without shared details" => lambda {
        sign_in
        get "/account"
      },
      "account settings" => lambda {
        sign_in
        get "/account/preferences"
      },
      "account settings with errors" => lambda {
        sign_in
        put "/directory/readers/#{@ann.id}", params: { reader: { email: "", current_password: "Pinewood7" } }
      },
      "profile form" => lambda {
        sign_in
        get "/account/edit_profile"
      },
      "profile form with every option" => lambda {
        %w[reader.show_honorifics? reader.show_dobs? reader.postal.use_organisation? reader.show_descriptions?].each { Radiant::Config[_1] = true }
        sign_in
        get "/account/edit_profile"
      },
      "public directory" => lambda {
        Radiant::Config["reader.directory_visibility"] = "public"
        sign_in
        get "/directory"
      },
      "private directory" => lambda {
        Radiant::Config["reader.directory_visibility"] = "private"
        sign_in
        get "/directory"
      },
      "grouped directory" => lambda {
        Radiant::Config["reader.directory_visibility"] = "grouped"
        sign_in
        get "/directory"
      },
      "no directory" => lambda {
        sign_in
        get "/directory"
      },
      "own page" => lambda {
        Radiant::Config["reader.show_descriptions?"] = true
        @ann.update!(description: "Grows *rimu*")
        sign_in
        get "/directory/profile"
      },
      "another reader's page" => lambda {
        sign_in
        get "/directory/readers/#{@bo.id}"
      },
      "an unshared reader's page" => lambda {
        @bo.update!(unshareable: true)
        sign_in
        get "/directory/readers/#{@bo.id}"
      },
      "groups" => lambda {
        sign_in
        get "/directory/groups"
      },
      "a group" => lambda {
        sign_in
        get "/directory/groups/#{@branch.id}"
      },
      "a message" => lambda {
        message = Message.create!(subject: "Field day", body: "See you at <r:recipient:name />'s")
        message.deliver([@ann])
        sign_in
        get "/directory/messages/#{message.id}"
      },
      "a message's email" => lambda {
        message = Message.create!(subject: "Field day", body: "See you <r:recipient:name />")
        message.deliver([@ann])
        sign_in
        get "/directory/messages/#{message.id}/preview"
      },
      "access denied" => lambda {
        sign_in
        get "/account/permission_denied"
      }
    }.freeze

    PAGES.each do |name, requests|
      test "the #{name} matches the old views" do
        freeze_time # the page says when it was drawn
        new, old = both_ways(&requests)
        assert_same_page old, new
        assert_match(/\S/, new.last)
      end
    end
  end
end
