require "rails/test_helper"
require_relative "../support/reader_pages"

module RadiantReader
  # Reader messages and group invitations in Radiant's admin: each page
  # rendered with the new ERB views and with copies of the old Haml views,
  # and the two compared; then what the pages do. Changes Dean decided
  # (19 Dec 2026): sending is a POST; the preview shows the email's body;
  # the sent times' colon; a message's groups are ticked in a popup that's
  # part of the form; the invitations need an admin, give one notice, skip
  # a reader that can't be saved, show an unreadable list's error and show
  # each column's own field.
  class AdminMessagesTest < ActionDispatch::IntegrationTest
    include ReaderPages

    setup do
      @admin = User.create!(name: "Admin", login: "admin", email: "admin@example.nz", password: "password",
                            password_confirmation: "password", admin: true)
      @editor = User.create!(name: "Editor", login: "editor", email: "editor@example.nz", password: "password",
                             password_confirmation: "password")
      @growers = Group.create!(name: "Tree Growers")
      @north = Group.create!(name: "Northland", parent: @growers)
      @growers.admit(@ann)
      @north.admit(@bo)
      @field_day = Message.create!(subject: "Spring field day", body: "Come along, <r:recipient:name />",
                                   filter_id: "", created_by: @admin)
      @field_day.groups << @growers
      @invitation = Message.create!(subject: "Join us", body: "Hello", function_id: "group_invitation", created_by: @admin)
      @invitation.groups << @growers
    end

    def admin_sign_in(login = "admin")
      post "/admin/login", params: { username_or_email: login, password: "password" }
      follow_redirect!
    end

    # The pages, both ways.

    test "the messages list is the same as before" do
      assert_same_page(*both_ways do
        admin_sign_in
        get "/admin/readers/messages"
      end)
      assert_select "td.name a", "Spring field day"
      assert_select "td.message_groups", "Tree Growers"
      assert_select "td.message_function", /Group invitation/i
      assert_select "a[data-turbo-method=delete][data-turbo-confirm*='Spring field day']"
    end

    test "the form's Available Tags lists every tag with its help, those only for emails first" do
      admin_sign_in
      get "/admin/readers/messages/new"
      assert_select "[data-controller=reference][data-reference-tags-url-value='/admin/readers/messages/tags'] a[data-action='reference#loadTags']",
                    "Available Tags"
      get "/admin/readers/messages/tags", params: { class_name: "Page" }
      assert_response :success
      assert_match(/\A\s*<div class="popup"/, response.body, "it goes in a popup, without the layout")
      assert_select ".popup[data-controller=reference] a[data-action='reference#closePopup']", "Close"
      assert_select ".popup_title", "Available Tags for messages"
      names = css_select(".tag_description h4").map { _1.text[/r:(\S+)/, 1] }
      assert_equal ::Page.tag_descriptions.keys.sort, names.sort
      emails = names.take_while { _1.match?(/\A(recipient|sender|site:)/) }
      assert_includes emails, "recipient:name"
      refute(names.drop(emails.size).any? { _1.start_with?("recipient") })
      assert_includes names, "children:each"
      assert_select ".tag_description pre code", /<r:recipient:name/
      get "/admin/logout"
      get "/admin/readers/messages/tags"
      assert_response :redirect
    end

    test "the new and edit pages are the same as before, but for the tags link" do
      form_bottom = Radiant::AdminUI.instance.message.edit.form_bottom
      form_bottom.delete("edit_tag_reference")
      assert_same_page(*both_ways do
        admin_sign_in
        get "/admin/readers/groups/#{@growers.id}/messages/new", params: { function: "group_welcome" }
      end)
      assert_select "form#message_form[action='/admin/readers/messages'][method=post]"
      assert_select "select#message_function_id option[selected][value=group_welcome]"
      assert_select "#groups_popup input[name='message[group_ids][]'][checked][value=?]", @growers.id.to_s
      assert_select "a#group_status_flag.restricted[data-action='popup#open']"

      assert_same_page(*both_ways do
        admin_sign_in
        get "/admin/readers/messages/#{@field_day.id}/edit"
      end)
      assert_select "form#message_form input[name=_method][value=put]"
      assert_select "input#message_subject[value=?]", "Spring field day"
      assert_select "form#message_form #groups_popup input[name='message[group_ids][]'][checked][value=?]", @growers.id.to_s
      assert_select "#groups_popup input[name='message[group_ids][]']:not([checked])[value=?]", @north.id.to_s
      assert_select "form#message_form input[type=hidden][name='message[group_ids][]'][value='']", 1, "unticking every group clears them"
    ensure
      form_bottom.unshift("edit_tag_reference")
    end

    test "a message's page is the same as before, with the email's body in its frame" do
      @field_day.reader_message_deliveries.create!(target_group_ids: [@north.id], created_at: Time.utc(2026, 9, 1, 12, 5, 30))
      assert_same_page(*both_ways do
        admin_sign_in
        get "/admin/readers/messages/#{@field_day.id}"
      end)
      assert_select "form[action='/admin/readers/messages/#{@field_day.id}/deliver'][method=post]"
      assert_select "form input[name=_method]", count: 0
      assert_select ".message_header li.subject strong", "Spring field day"
      assert_select ".message_header li.to strong", "ann@example.nz"
      assert_select ".message_header li.from strong", "Tree Growers <office@example.nz>"
      assert_select "iframe.message_body[src=?]", "http://www.example.com/admin/readers/messages/#{@field_day.id}/preview"
      assert_select "label[for=delivery_to_all]", "Everyone (one person)"
      assert_select "input#delivery_to_selected_groups[checked]"
      assert_select "ul#select_groups li#group_#{@north.id} input[name='group_ids[]']"
      assert_select "input[value=newsletter_and_selected_groups]", count: 0
      assert_select "#deliveries td", "01 Sep 2026 at 12:05:30"
      assert_select "#deliveries a.group_link", "Northland"

      get "/admin/readers/messages/#{@field_day.id}/preview"
      assert_includes response.body, "Come along, Ann Smith"
    end

    test "the invitation pages are the same as before" do
      assert_same_page(*both_ways do
        admin_sign_in
        get "/admin/readers/groups/#{@growers.id}/group_invitations/new"
      end)
      assert_select "form#preview_form[data-turbo=false] textarea#readerlist", 1, "or a browser shows nothing"

      list = "Cy, Kemp, cy@example.nz, 021 555, Kemp Forestry\nBo, Li, bo@example.nz, 09 123, Li Timber\n, , not-an-address"
      @bo.update!(post_organisation: "Li Timber", phone: "09 123")
      assert_same_page(*both_ways do
        admin_sign_in
        post "/admin/readers/groups/#{@growers.id}/group_invitations", params: { readerlist: list }
      end)
      assert_select "tr.import input[name='import_reader[]'][value='0'][checked]"
      assert_select "tr.import input[name='reader_0[post_organisation]'][value=?]", "Kemp Forestry"
      assert_select "tr.invite input[name='invite_reader[]'][value=?][checked]", @bo.id.to_s
      assert_select "tr.invite input[name='reader_1[post_organisation]'][disabled][value=?]", "Li Timber"
      assert_select "tr.import input[name='import_reader[]'][value='2']:not([checked])"
      assert_select "input[name='reader_2[email]'].with_error"
    end

    test "with no invitation message, the page says to write one" do
      @invitation.destroy
      admin_sign_in
      get "/admin/readers/groups/#{@growers.id}/group_invitations/new"
      assert_select "form#preview_form", count: 0
      assert_select "a.action[href*='function=group_invitation']"
    end

    test "a group without its own invitation uses the one for every group, which knows the group" do
      @invitation.destroy
      ::Page.create!(title: "Home", slug: "/", breadcrumb: "Home")
      every = Message.create!(subject: "Come in", body: "Join <r:group><r:name /></r:group>", function_id: "group_invitation")
      admin_sign_in
      get "/admin/readers/groups/#{@north.id}/group_invitations/new"
      assert_select "form#preview_form"
      assert_select "strong a", "Come in"
      assert_select "a.action[href*='groups/#{@north.id}/messages/new?function=group_invitation']"
      get "/admin/readers/groups/#{@north.id}"
      assert_select "#group_messages p", /Come in\s+\(the one for every group\)/
      get "/admin/readers/messages/#{every.id}"
      assert_select "#deliver p", /It's for every group that has none of its own/

      post "/admin/readers/groups/#{@north.id}/group_invitations",
           params: { import_reader: ["0"], reader_0: { forename: "Di", surname: "Moss", email: "di@example.nz" } }
      assert_equal ["Join Northland"], ActionMailer::Base.deliveries.map { _1.body.to_s }

      own = Message.create!(subject: "Northland's", body: "Hi", function_id: "group_invitation").tap { _1.permit(@north) }
      get "/admin/readers/groups/#{@north.id}/group_invitations/new"
      assert_select "strong a", { count: 0 }, "its own needs no telling"
      post "/admin/readers/groups/#{@north.id}/group_invitations",
           params: { import_reader: ["0"], reader_0: { forename: "Ed", surname: "Moss", email: "ed@example.nz" } }
      assert_equal own.subject, ActionMailer::Base.deliveries.last.subject
    end

    # The Function menu (Dean, 2 Jan 2027).

    test "the invitation, which nothing sends, is offered only to a message that has it" do
      admin_sign_in
      get "/admin/readers/messages/new"
      assert_equal ["", "welcome", "group_welcome", "group_invitation", "password_reset", "activation"],
                   css_select("#message_function_id option").map { _1["value"].to_s }
      assert_select ".when_sent:not([hidden])", 1
      assert_select ".when_sent:not([hidden])", /once it's saved, you choose who to send it to/

      old = Message.create!(subject: "Registered!", body: "Hi", function_id: "invitation")
      get "/admin/readers/messages/#{old.id}/edit"
      assert_select "#message_function_id option[selected][value=invitation]"
      assert_select ".when_sent[data-function=invitation]:not([hidden])", /nothing on the site uses/
      put "/admin/readers/messages/#{old.id}", params: { message: { subject: "Registered", function_id: "invitation", group_ids: [""] } }
      assert_equal "Registered", old.reload.subject
      get "/admin/readers/messages/#{old.id}"
      assert_select "#deliver p", /This message isn't sent/
      assert_select "#deliver p", { text: /sent automatically/, count: 0 }
    end

    test "every function on offer says when it's sent" do
      admin_sign_in
      get "/admin/readers/messages/new", params: { function: "welcome" }
      assert_select ".when_sent:not([hidden])", "From when it's saved, the site sends it by itself when someone confirms their email address, " \
                                                "or an administrator adds them as a reader."
      assert_equal css_select("#message_function_id option").map { _1["value"].to_s }, css_select(".when_sent").map { _1["data-function"].to_s }
      assert(css_select(".when_sent").all? { _1.text.present? })
      assert_select "#message_form .when_sent", css_select(".when_sent").size, "where the script looks for them"
      assert_no_match(/translation.missing/i, response.body)
    end

    test "a group's welcome needs a group" do
      admin_sign_in
      post "/admin/readers/messages", params: { message: { subject: "Hello", body: "Hi", function_id: "group_welcome", group_ids: [""] } }
      assert_response :unprocessable_entity
      assert_includes response.body, ERB::Util.h("a group's welcome needs a group")
      assert_select "#message_function_id option[selected][value=group_welcome]"
      refute Message.exists?(subject: "Hello")

      post "/admin/readers/messages", params: { message: { subject: "Hello", body: "Hi", function_id: "group_welcome", group_ids: ["", @north.id] } }
      hello = Message.find_by!(subject: "Hello")
      put "/admin/readers/messages/#{hello.id}", params: { message: { subject: "Hello", function_id: "group_welcome", group_ids: [""] } }
      assert_response :unprocessable_entity
      assert_equal [@north], hello.reload.groups.to_a, "it keeps the group it had"
      get "/admin/readers/messages/#{hello.id}"
      assert_select "#deliver p", /invited into the group, or a member of the group confirms/
      @north.update!(name: "North & <b>West</b>")
      get "/admin/readers/messages/#{hello.id}"
      assert_select "#deliver p a[href$='/admin/readers/groups/#{@north.id}']", "North & <b>West</b>", "a link, with its name escaped"

      stray = Message.create!(subject: "Stray", body: "Hi", function_id: "group_welcome")
      get "/admin/readers/messages/#{stray.id}"
      assert_select "#deliver p", /isn't sent, because it has no group/
      ::Page.create!(title: "Home", slug: "/", breadcrumb: "Home")
      get "/admin/readers/groups/#{@growers.id}"
      assert_select "#group_messages a", { text: "Stray", count: 0 }, "it isn't this group's welcome"
      assert_select "#group_messages a.create[href*='function=group_welcome']"
    end

    # What they do.

    test "a message is made with its groups, changed, ungrouped and deleted" do
      admin_sign_in
      post "/admin/readers/messages", params: { message: { subject: "AGM", body: "Come", group_ids: ["", @north.id] } }
      agm = Message.find_by!(subject: "AGM")
      assert_redirected_to "/admin/readers/messages/#{agm.id}"
      assert_equal [@north], agm.groups.to_a

      put "/admin/readers/messages/#{agm.id}", params: { message: { subject: "The AGM", group_ids: [""] } }
      assert_equal "The AGM", agm.reload.subject
      assert_empty agm.groups, "no ticks, no groups"

      put "/admin/readers/messages/#{agm.id}", params: { message: { subject: "The AGM" }, continue: "Save and continue" }
      assert_redirected_to "/admin/readers/messages/#{agm.id}/edit"

      delete "/admin/readers/messages/#{agm.id}"
      assert_redirected_to "/admin/readers/messages"
      refute Message.exists?(agm.id)
    end

    test "a message is sent to everyone, the unsent, the inactive or selected groups, and each send recorded" do
      admin_sign_in
      post "/admin/readers/messages/#{@field_day.id}/deliver", params: { delivery: "selected_groups", group_ids: [@north.id] }
      assert_redirected_to "/admin/readers/messages/#{@field_day.id}"
      assert_equal ["bo@example.nz"], ActionMailer::Base.deliveries.flat_map(&:to)
      assert_equal "Message delivered", flash[:notice]
      assert_equal [[@north.id]], @field_day.reader_message_deliveries.map(&:target_group_ids)
      assert @field_day.reload.published?
      assert @field_day.sent_at

      ActionMailer::Base.deliveries.clear
      post "/admin/readers/messages/#{@field_day.id}/deliver", params: { delivery: "unsent" }
      assert_equal ["ann@example.nz"], ActionMailer::Base.deliveries.flat_map(&:to), "the message's group, less those sent it"

      ActionMailer::Base.deliveries.clear
      post "/admin/readers/messages/#{@field_day.id}/deliver", params: { delivery: "selected_groups" }
      assert_empty ActionMailer::Base.deliveries
      assert_equal "All deliveries failed", flash[:error], "no groups chosen, no one sent to"

      post "/admin/readers/messages/#{@field_day.id}/deliver", params: { delivery: "nonsense" }
      assert_redirected_to "/admin/readers/messages/#{@field_day.id}"
      assert_empty ActionMailer::Base.deliveries
      assert_equal 2, @field_day.reader_message_deliveries.count
    end

    test "another extension can add a delivery option" do
      original = Admin::MessagesController.delivery_options
      Admin::MessagesController.add_delivery_option("just_bo", label: "reader_extension.selected_groups",
                                                               offered: ->(message) { message.subject.start_with?("Spring") }) do |_message, groups|
        Reader.in_any_group(groups).where(email: "bo@example.nz")
      end
      admin_sign_in
      get "/admin/readers/messages/#{@field_day.id}"
      assert_select "input#delivery_to_just_bo[rel='toggle[select_groups]']"
      post "/admin/readers/messages/#{@field_day.id}/deliver", params: { delivery: "just_bo", group_ids: [@growers.id, @north.id] }
      assert_equal ["bo@example.nz"], ActionMailer::Base.deliveries.flat_map(&:to)

      @field_day.reload.update!(subject: "Autumn field day")
      get "/admin/readers/messages/#{@field_day.id}"
      assert_select "input#delivery_to_just_bo", { count: 0 }, "offered only where it says"
    ensure
      Admin::MessagesController.delivery_options = original
    end

    test "an added option can sit after Selected groups and say when it finds no one" do
      original = Admin::MessagesController.delivery_options
      Admin::MessagesController.add_delivery_option("before", label: "reader_extension.everyone") { |_message, _groups| [] }
      Admin::MessagesController.add_delivery_option("nobody", label: "reader_extension.everyone_unsent", after_selected_groups: true,
                                                              none_found: "reader_extension.message_delivered") { |_message, _groups| [] }
      admin_sign_in
      get "/admin/readers/messages/#{@field_day.id}"
      ids = css_select(".radio_group input[type=radio]").map { _1["id"] }
      assert_equal %w[delivery_to_before delivery_to_selected_groups delivery_to_nobody], ids.last(3)

      post "/admin/readers/messages/#{@field_day.id}/deliver", params: { delivery: "nobody", group_ids: [@north.id] }
      assert_redirected_to "/admin/readers/messages/#{@field_day.id}"
      assert_equal "Message delivered", flash[:notice], "the option's own notice"
      assert_nil flash[:error]
      assert_empty ActionMailer::Base.deliveries
      assert_empty @field_day.reload.reader_message_deliveries
      assert_not @field_day.published?

      post "/admin/readers/messages/#{@field_day.id}/deliver", params: { delivery: "before", group_ids: [@north.id] }
      assert_equal "All deliveries failed", flash[:error], "without one, as before"
    ensure
      Admin::MessagesController.delivery_options = original
    end

    test "sending needs the page's form: a POST with Radiant's token" do
      ActionController::Base.allow_forgery_protection = true
      admin_sign_in
      get "/admin/readers/messages/#{@field_day.id}/deliver", params: { delivery: "all" }
      assert_equal "site", Rails.application.routes.recognize_path("/admin/readers/messages/#{@field_day.id}/deliver")[:controller],
                   "a link isn't a route: it goes to Radiant's pages"
      assert_raises(ActionController::InvalidAuthenticityToken) do
        post "/admin/readers/messages/#{@field_day.id}/deliver", params: { delivery: "all" }
      end
      assert_empty ActionMailer::Base.deliveries
      get "/admin/readers/messages/#{@field_day.id}"
      token = css_select("form#new_message input[name=authenticity_token], form[action$=deliver] input[name=authenticity_token]").first["value"]
      post "/admin/readers/messages/#{@field_day.id}/deliver", params: { delivery: "all", authenticity_token: token }
      assert_equal ["ann@example.nz"], ActionMailer::Base.deliveries.flat_map(&:to)
    ensure
      ActionController::Base.allow_forgery_protection = false
    end

    test "people are invited: those here join and get the welcome, new ones are made and get the invitation" do
      Message.create!(subject: "Welcome, grower", body: "Hi", function_id: "group_welcome").groups << @growers
      @bo.update!(activated_at: 1.day.ago) # only active readers get a group's welcome, as before
      admin_sign_in
      post "/admin/readers/groups/#{@growers.id}/group_invitations",
           params: { invite_reader: [@bo.id], import_reader: %w[0 1],
                     reader_0: { forename: "Cy", surname: "Kemp", email: "cy@example.nz", post_organisation: "Kemp Forestry", admin: "1" },
                     reader_1: { forename: "Di", surname: "Moss", email: "di@example.nz" } }
      assert_redirected_to "/admin/readers/groups/#{@growers.id}"
      assert_equal "1 existing and 2 new readers invited into the Tree Growers group", flash[:notice]
      assert_nil flash[:error]
      cy = Reader.find_by!(email: "cy@example.nz")
      assert cy.is_in?(@growers) && @bo.reload.is_in?(@growers)
      assert_equal "Kemp Forestry", cy.post_organisation
      assert_equal({ "bo@example.nz" => ["Welcome, grower"], "cy@example.nz" => ["Join us"], "di@example.nz" => ["Join us"] },
                   ActionMailer::Base.deliveries.group_by { _1.to.first }.transform_values { _1.map(&:subject) })
    end

    test "checking a list changes nobody who's already here" do
      admin_sign_in
      before = @ann.reload.attributes
      assert_no_difference -> { Reader.count } do
        post "/admin/readers/groups/#{@north.id}/group_invitations", params: { readerlist: "Ann, Smith, ann@example.nz\nCy, Kemp, cy@example.nz" }
      end
      assert_select "tr.invite", 1
      assert_select "tr.import input[type=checkbox][checked]", 1
      assert_equal before, @ann.reload.attributes
      assert @ann.valid_password?("Pinewood7")
    end

    test "a new reader that can't be saved is skipped and named, and the rest are invited" do
      admin_sign_in
      post "/admin/readers/groups/#{@growers.id}/group_invitations",
           params: { import_reader: %w[0 1],
                     reader_0: { forename: "Ann", surname: "Again", email: "ann@example.nz" },
                     reader_1: { forename: "Di", surname: "Moss", email: "di@example.nz" } }
      assert_equal "1 new readers invited into the Tree Growers group", flash[:notice]
      assert_match(/\ANot invited: ann@example.nz \(.+\)\z/, flash[:error])
      assert Reader.find_by!(email: "di@example.nz").is_in?(@growers)
      assert_equal 1, Reader.where(email: "ann@example.nz").count
    end

    test "a list that can't be read is shown again with the reason" do
      admin_sign_in
      post "/admin/readers/groups/#{@growers.id}/group_invitations", params: { readerlist: "Cy, \"Kemp, cy@example.nz\nDi" }
      assert_response :unprocessable_entity
      assert_select "p.error", /The list could not be read/
      assert_select "textarea#readerlist", /Kemp/
    end

    test "only admins reach any of it" do
      admin_sign_in("editor")
      [[:get, "/admin/readers/messages"], [:get, "/admin/readers/messages/#{@field_day.id}"],
       [:post, "/admin/readers/messages/#{@field_day.id}/deliver", { delivery: "all" }],
       [:get, "/admin/readers/groups/#{@growers.id}/group_invitations/new"],
       [:post, "/admin/readers/groups/#{@growers.id}/group_invitations",
        { import_reader: ["0"], reader_0: { forename: "Cy", surname: "Kemp", email: "cy@example.nz" } }]].each do |verb, path, params|
        send(verb, path, params: params || {})
        assert_redirected_to "/admin/pages", "#{verb} #{path}"
      end
      assert_empty ActionMailer::Base.deliveries
      refute Reader.exists?(email: "cy@example.nz")
    end
  end
end
