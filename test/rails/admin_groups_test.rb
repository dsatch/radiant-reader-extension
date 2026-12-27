require "rails/test_helper"
require_relative "../support/reader_pages"

module RadiantReader
  # Reader groups in Radiant's admin: the tree, new, edit, a group's page
  # with its membership and page ticks, and reordering, each rendered with
  # the new ERB views and with copies of the old Haml views, and the two
  # compared; then what the pages do. Changes Dean decided (19 Dec 2026):
  # every page needs an admin, the ticks send a form. Deleting asks on a
  # page of its own (28 Dec 2026).
  class AdminGroupsTest < ActionDispatch::IntegrationTest
    include ReaderPages

    setup do
      @admin = User.create!(name: "Admin", login: "admin", email: "admin@example.nz", password: "password",
                            password_confirmation: "password", admin: true)
      @editor = User.create!(name: "Editor", login: "editor", email: "editor@example.nz", password: "password",
                             password_confirmation: "password")
      layout = Layout.create!(name: "Plain", content: "<r:content />")
      @home = Page.create!(title: "Home", slug: "/", breadcrumb: "Home", status_id: Status[:published].id, layout:)
      @about = Page.create!(title: "About", slug: "about", breadcrumb: "About", status_id: Status[:published].id, parent: @home)
      @minutes = Page.create!(title: "Minutes", slug: "minutes", breadcrumb: "Minutes", status_id: Status[:published].id, parent: @about)
      @growers = Group.create!(name: "Tree Growers", description: "Everyone who grows", homepage: @about)
      @north = Group.create!(name: "Northland", parent: @growers, position: 2)
      @south = Group.create!(name: "Southland", parent: @growers, position: 1)
      @growers.admit(@ann)
      @about.groups << @growers
      Message.create!(subject: "Welcome to the growers", body: "Hi", function_id: "group_welcome").tap { _1.groups << @growers }
      Message.create!(subject: "Spring field day", body: "Come", sent_at: Time.utc(2026, 9, 1)).tap { _1.groups << @growers }
    end

    def admin_sign_in(login = "admin")
      post "/admin/login", params: { username_or_email: login, password: "password" }
      follow_redirect!
    end

    # The pages, both ways.

    test "the admin stylesheet's pictures are found" do
      get ActionController::Base.helpers.asset_path("admin/reader_group.css")
      assert_response :success
      %w[chk_on chk_off].each { |picture| assert_match %r{url\("/assets/admin/#{picture}-\h+\.svg"\)}, response.body }
    end

    test "the groups tree is the same as before" do
      assert_same_page(*both_ways do
        admin_sign_in
        get "/admin/readers/groups"
      end)
      assert_select "tr.level_0 td.name a", "Tree Growers"
      assert_equal %w[Southland Northland], css_select("tr.level_1 td.name a").map(&:text), "subgroups by position"
      assert_select "tr.level_0 td.home a", "About"
      assert_select "tr.level_0 td.members", "1"
      assert_select "tr.level_0 td.pages", "1"
      assert_select "tr.level_0 a[href=?]", "http://www.example.com/admin/readers/groups/#{@growers.id}/reorder", text: "Reorder"
      assert_select "a[href='http://www.example.com/admin/readers/groups/#{@growers.id}/remove']"
    end

    test "the new group page is the same as before, under the chosen parent" do
      assert_same_page(*both_ways do
        admin_sign_in
        get "/admin/readers/groups/new", params: { parent_id: @growers.id }
      end)
      assert_select "select#group_parent_id option[selected][value=?]", @growers.id.to_s
      assert_select "select#group_parent_id option", text: ". Northland"
      assert_select "select#group_homepage_id option", text: ". . Minutes"
      assert_select "input[type=submit][value=?]", "Create group"
    end

    test "the edit page is the same as before, without the group itself as a parent" do
      assert_same_page(*both_ways do
        admin_sign_in
        get "/admin/readers/groups/#{@growers.id}/edit"
      end)
      assert_select "input#group_name[value=?]", "Tree Growers"
      assert_select "select#group_parent_id option", text: "Tree Growers", count: 0
      assert_select "select#group_homepage_id option[selected]", ". About"
    end

    test "a group's page is the same as before" do
      @minutes.groups << @north
      assert_same_page(*both_ways do
        admin_sign_in
        get "/admin/readers/groups/#{@growers.id}"
      end)
      assert_select "h1", /Group:\s+Tree Growers/
      assert_select "#group_messages p.ruled strong a", "Welcome to the growers"
      assert_select "#group_messages a.create[href*='function=group_invitation']"
      assert_select "#group_messages span.sent", /last sent/
      assert_select "#page_holder_#{@about.id} > form button.fake_checkbox.checked", "About"
      assert_select "#page_holder_#{@minutes.id} > span.fake_checkbox.inherited", "Minutes"
      assert_select "#page_holder_#{@home.id} > form button.fake_checkbox:not(.checked)", "Home"
      assert_select "#reader_holder_#{@ann.id} button.fake_checkbox.checked", "annie"
      assert_select "#reader_holder_#{@ann.id} turbo-frame#role_#{@ann.membership_of(@growers).id} a.inplace", "member"
      assert_select "#reader_holder_#{@bo.id} button.fake_checkbox.unchecked"
    end

    test "the reorder page is the same as before" do
      assert_same_page(*both_ways do
        admin_sign_in
        get "/admin/readers/groups/#{@growers.id}/reorder"
      end)
      assert_equal %w[Southland Northland], css_select("ul#children li.group[draggable=true]").map(&:text)
      assert_select "form input#sort_order[type=hidden]"
    end

    test "the role form is the same as before" do
      membership = @ann.membership_of(@growers)
      assert_same_page(*both_ways do
        admin_sign_in
        get "/admin/readers/memberships/#{membership.id}/edit", params: { group_id: @growers.id }, headers: { "Turbo-Frame" => "role_#{membership.id}" }
      end)
      assert_select "turbo-frame#role_#{membership.id} form.inplace input.minibox[name='membership[role]']"
    end

    # What they do.

    test "a group is made, changed and deleted" do
      admin_sign_in
      post "/admin/readers/groups", params: { group: { name: "Waikato", parent_id: @growers.id, homepage_id: @minutes.id } }
      waikato = Group.find_by!(name: "Waikato")
      assert_redirected_to "/admin/readers/groups"
      assert_equal @growers.id, waikato.parent_id
      assert_equal @minutes, waikato.homepage

      patch "/admin/readers/groups/#{waikato.id}", params: { group: { name: "Waikato branch", parent_id: "" } }
      assert waikato.reload.root?
      assert_equal "Waikato branch", waikato.name

      delete "/admin/readers/groups/#{waikato.id}"
      refute Group.exists?(waikato.id)
    end

    test "subgroups are put in order" do
      admin_sign_in
      post "/admin/readers/groups/#{@growers.id}/reorder", params: { sort_order: "#{@north.id},#{@south.id},x" }
      assert_redirected_to "/admin/readers/groups"
      assert_equal [@north, @south], @growers.children.to_a
    end

    test "a membership is ticked and unticked in place with Turbo, or with the page reloaded" do
      admin_sign_in
      post "/admin/readers/memberships/toggle", params: { group_id: @growers.id, reader_id: @bo.id }, as: :turbo_stream
      assert @bo.reload.is_in?(@growers)
      assert_equal Mime[:turbo_stream], response.media_type
      assert_select "turbo-stream[action=update][target=reader_holder_#{@bo.id}] button.checked", "Bo Li"

      post "/admin/readers/memberships/toggle", params: { group_id: @growers.id, reader_id: @bo.id }
      refute @bo.reload.is_in?(@growers)
      assert_redirected_to "/admin/readers/groups/#{@growers.id}"
      assert_equal "Bo Li removed from group Tree Growers", flash[:notice]
    end

    test "a page is ticked and unticked for a group" do
      admin_sign_in
      post "/admin/readers/permissions/toggle", params: { group_id: @north.id, page_id: @home.id }, as: :turbo_stream
      assert @home.reload.has_group?(@north)
      assert_select "turbo-stream[target=page_holder_#{@home.id}] button.checked", "Home"
      post "/admin/readers/permissions/toggle", params: { group_id: @north.id, page_id: @home.id }
      refute @home.reload.has_group?(@north)
      assert_equal "Home released from group Northland", flash[:notice]
    end

    test "a member's role is changed in place" do
      membership = @ann.membership_of(@growers)
      admin_sign_in
      patch "/admin/readers/memberships/#{membership.id}", params: { group_id: @growers.id, membership: { role: "Treasurer", admin: "1" } },
                                                           as: :turbo_stream
      assert_equal ["Treasurer", true], membership.reload.values_at(:role, :admin)
      assert_select "turbo-stream[action=replace][target=role_#{membership.id}] a.inplace", "Treasurer"
    end

    test "the ticks need Radiant's forgery check, and a POST" do
      ActionController::Base.allow_forgery_protection = true
      admin_sign_in
      assert_raises(ActionController::InvalidAuthenticityToken) do
        post "/admin/readers/memberships/toggle", params: { group_id: @growers.id, reader_id: @bo.id }
      end
      refute @bo.reload.is_in?(@growers), "no token, no change"
      get "/admin/readers/memberships/toggle", params: { group_id: @growers.id, reader_id: @bo.id }
      assert_response :not_found, "a link isn't a route: it goes to Radiant's page not found"
      refute @bo.reload.is_in?(@growers), "a link can't change it"
      get "/admin/readers/groups/#{@growers.id}"
      token = css_select("#reader_holder_#{@bo.id} form input[name=authenticity_token]").first["value"]
      post "/admin/readers/memberships/toggle", params: { group_id: @growers.id, reader_id: @bo.id, authenticity_token: token }
      assert @bo.reload.is_in?(@growers), "the tick's own form goes through"
    ensure
      ActionController::Base.allow_forgery_protection = false
    end

    test "only admins reach any of it" do
      admin_sign_in("editor")
      membership = @ann.membership_of(@growers)
      [[:get, "/admin/readers/groups"], [:get, "/admin/readers/groups/#{@growers.id}"],
       [:get, "/admin/readers/groups/#{@growers.id}/reorder"],
       [:get, "/admin/readers/groups/#{@growers.id}/remove"], [:delete, "/admin/readers/groups/#{@growers.id}"],
       [:post, "/admin/readers/groups/#{@growers.id}/reorder", { sort_order: "#{@north.id},#{@south.id}" }],
       [:post, "/admin/readers/memberships/toggle", { group_id: @growers.id, reader_id: @bo.id }],
       [:post, "/admin/readers/permissions/toggle", { group_id: @growers.id, page_id: @home.id }],
       [:get, "/admin/readers/memberships/#{membership.id}/edit", { group_id: @growers.id }],
       [:patch, "/admin/readers/memberships/#{membership.id}", { group_id: @growers.id, membership: { role: "Boss" } }]].each do |verb, path, params|
        send(verb, path, params: params || {})
        assert_redirected_to "/admin/pages", "#{verb} #{path}"
      end
      refute @bo.reload.is_in?(@growers)
      refute @home.reload.has_group?(@growers)
      assert_equal [@south, @north], @growers.children.to_a
      assert_nil membership.reload.role
    end

    # About is for the growers, and Minutes, below it, is private because
    # About is.
    test "the remove page says what goes with a group" do
      admin_sign_in
      get "/admin/readers/groups/#{@growers.id}/remove"
      assert_response :success
      assert_select "#group_removal li", /2 groups below it go too: Southland and Northland/
      assert_select "#group_removal li", /One person leaves it/
      assert_equal %w[About Minutes], css_select("#private_pages li a").map(&:text)
      assert_select "#pages_fate", /Check these pages before you delete the group\.\s+When the group is deleted, they'll be unpublished/
      assert_select "a[href='/admin/readers/groups/#{@growers.id}']", "See every page for this group"
      Radiant::Config["reader.unpublish_private_pages?"] = false
      get "/admin/readers/groups/#{@growers.id}/remove"
      assert_select "#pages_fate", /they'll stay published/
      assert_no_match(/translation missing/i, response.body)
    end

    test "deleting a group unpublishes the pages only it kept private" do
      admin_sign_in
      delete "/admin/readers/groups/#{@growers.id}"
      assert_redirected_to "http://www.example.com/admin/readers/groups"
      assert_equal 0, Group.count
      assert_equal [true, false, false], [@home, @about, @minutes].map { _1.reload.published? }
      reset!
      %w[/about/ /about/minutes/].each do |path|
        get path
        assert_response :not_found, path
      end
    end

    test "with the setting off, its pages stay published, and open to everyone" do
      Radiant::Config["reader.unpublish_private_pages?"] = false
      admin_sign_in
      delete "/admin/readers/groups/#{@growers.id}"
      assert @about.reload.published?
      reset!
      get "/about/"
      assert_response :success
    end

    test "deleted any other way, its private pages are unpublished too" do
      @growers.destroy
      refute @about.reload.published?
    end

    test "pages another group still keeps private stay as they are" do
      other = Group.create!(name: "Committee")
      @minutes.groups << other
      deep = Page.create!(title: "Drafts", slug: "deep", breadcrumb: "Drafts", status_id: Status[:published].id, parent: @minutes)
      @growers.destroy
      assert_equal [false, true, true], [@about, @minutes, deep].map { _1.reload.published? }, "the minutes and below are the committee's"
      @about.update!(status_id: Status[:published].id)
      @about.groups << [other, @bos = Group.create!(name: "Bo's")]
      @bos.destroy
      assert @about.reload.published?
    end

    test "a page for groups that all go together is unpublished" do
      @about.groups << @north
      removal = GroupRemoval.new(@north)
      assert_empty removal.pages, "the growers still keep it"
      assert_equal [@about, @minutes], GroupRemoval.new(@growers).pages
      @minutes.update!(status_id: Status[:draft].id)
      assert_equal [@about], GroupRemoval.new(@growers).open_pages
    end
  end
end
