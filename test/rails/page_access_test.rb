require "rails/test_helper"
require_relative "../support/reader_pages"

module RadiantReader
  # Group permissions on Radiant's pages: the old site controller and page
  # specs' cases first, then the cases they didn't cover. A page below a
  # group's page is that group's too (Dean, 16 Dec 2026).
  class PageAccessTest < ActionDispatch::IntegrationTest
    include ReaderPages

    setup do
      layout = Layout.create!(name: "Plain", content: "<r:content />")
      @home = page("Home", "/", "Hello world!", layout:)
      @parent = page("Parent", "parent", "Parent body.", parent: @home)
      @child = page("Child", "child", "Child body.", parent: @parent)
      @news = page("News", "news", "News body.", parent: @home)
      @members = Group.create!(name: "Members")
      @council = Group.create!(name: "Council")
      @parent.groups << @members
      @news.groups << @council
      @members.admit(@ann)
    end

    def page(title, slug, body, parent: nil, layout: Layout.find_by(name: "Plain"))
      Page.create!(title:, slug:, breadcrumb: title, status_id: Status[:published].id, layout:, parent:).tap do
        _1.parts.create!(name: "body", content: body)
      end
    end

    # site_controller_spec.rb

    test "with no reader, an ungrouped page shows" do
      get "/"
      assert_response :success
      assert_equal "Hello world!", response.body
    end

    test "with no reader, a grouped page redirects to sign in" do
      get "/parent/"
      assert_redirected_to "/account/login"
      assert_equal I18n.t("reader_extension.page_not_public"), flash[:notice]
    end

    test "a reader sees an ungrouped page and a page of her group" do
      sign_in
      get "/"
      assert_equal "Hello world!", response.body
      get "/parent/"
      assert_response :success
      assert_equal "Parent body.", response.body
    end

    test "a reader is turned away from a page of another group" do
      sign_in
      get "/news/"
      assert_response :success
      assert_select "p.exception", I18n.t("reader_extension.page_permission_denied")
      assert_select "#body p", /#{Regexp.escape(I18n.t("reader_extension.explain_access_error"))}/
      assert_select "#page h1", I18n.t("reader_extension.access_denied"), "in the reader's layout"
      assert_select "#section_navigation a[href=?]", "http://www.example.com/account", text: "Your account"
    end

    # Dean's addition (19 Dec 2026): the groups with access, those the
    # reader may see by the directory setting, public ones with a link to
    # join, and a region for other extensions.

    test "the denied page names the groups with access the reader may see" do
      Radiant::Config["reader.directory_visibility"] = "private"
      @branch = Group.create!(name: "Waikato", public: true)
      @news.groups << @branch
      sign_in
      get "/news/"
      assert_select ".groups_with_access li", 2
      assert_select ".groups_with_access li", /Council/
      assert_select ".groups_with_access li", /Waikato/ do
        assert_select "a[href=?]", "http://www.example.com/account/preferences", text: "join"
      end
      assert_select ".groups_with_access li", text: /Council/ do
        assert_select "a", 0, "a private group has no join link"
      end
    end

    test "with groups shown only to their members, it names none" do
      Radiant::Config["reader.directory_visibility"] = "grouped"
      sign_in
      get "/news/"
      assert_select ".groups_with_access", 0
      assert_select "p.exception", I18n.t("reader_extension.page_permission_denied")
    end

    test "a page's inherited groups are named too" do
      Radiant::Config["reader.directory_visibility"] = "public"
      page("Secret", "secret", "Secret body.", parent: @news)
      sign_in
      get "/news/secret/"
      assert_select ".groups_with_access li", text: /Council/
    end

    test "below a members-only page, a Council page needs both (Dean, 20 Dec 2026)" do
      Radiant::Config["reader.directory_visibility"] = "public"
      minutes = page("Minutes", "minutes", "Minutes body.", parent: @parent)
      minutes.groups << @council
      sign_in
      get "/parent/minutes/"
      assert_select "p.exception", I18n.t("reader_extension.page_permission_denied")
      assert_equal ["Council"], css_select(".groups_with_access li").map { _1.text.strip }
      @council.admit(@ann)
      get "/parent/minutes/"
      assert_response :success
      assert_equal "Minutes body.", response.body
    end

    test "another extension can add to the denied page" do
      Radiant::Config["reader.directory_visibility"] = "private"
      Radiant::AdminUI.instance.account.not_allowed.access << "radiant_reader/shared/way_in_test"
      dir = Dir.mktmpdir
      FileUtils.mkdir_p("#{dir}/radiant_reader/shared")
      File.write("#{dir}/radiant_reader/shared/_way_in_test.html.erb",
                 %(<p class="way_in"><%= @groups_with_access.map(&:name).join(",") %></p>))
      RadiantReader::ApplicationController.prepend_view_path(dir)
      sign_in
      get "/news/"
      assert_select "p.way_in", "Council"
    ensure
      Radiant::AdminUI.instance.account.not_allowed.access.delete("radiant_reader/shared/way_in_test")
      RadiantReader::ApplicationController.view_paths = RadiantReader::ApplicationController.view_paths.to_a.reject { _1.to_s == dir }
      FileUtils.remove_entry(dir) if dir
    end

    # page_spec.rb

    test "a page with groups is visible to its members only, one without to everyone" do
      assert_equal [@members], @parent.groups.to_a
      assert @parent.visible_to?(@ann)
      refute @parent.visible_to?(@bo)
      refute @parent.visible_to?(nil)
      assert @home.visible_to?(@bo)
    end

    test "a page below a group's page is visible to its members only" do
      assert @child.visible_to?(@ann)
      refute @child.visible_to?(@bo)
    end

    # Not in the old specs.

    test "the page below is protected on the site too" do
      get "/parent/child/"
      assert_redirected_to "/account/login"
      sign_in
      get "/parent/child/"
      assert_equal "Child body.", response.body
    end

    test "a reader who hasn't activated is asked to" do
      @members.admit(@bo)
      post "/account/reader_session", params: { reader_session: { email: "bo@example.nz", password: "Kauri88" } }
      get "/parent/"
      assert_redirected_to "/account/reader_activation"
    end

    test "an admin's reader sees every page" do
      User.create!(name: "Edmin", login: "edmin", email: "ed@example.nz", password: "Rimu-2026",
                   password_confirmation: "Rimu-2026", admin: true)
      post "/admin/login", params: { username_or_email: "edmin", password: "Rimu-2026" }
      follow_redirect!
      get "/news/"
      assert_equal "News body.", response.body
    end

    test "a restricted page isn't cached; an open one is" do
      get "/"
      assert_match "public", response.headers["Cache-Control"]
      sign_in
      get "/parent/"
      assert_match "private", response.headers["Cache-Control"]
      assert_match "no-cache", response.headers["Cache-Control"]
      refute @child.cache?, "below a group's page too"
      assert @home.cache?
    end

    test "the chain, and the groups a page inherits for the admin tree" do
      assert_equal [[], [@members.id], []], @child.group_chain
      assert_equal [@members], @child.inherited_groups
      assert @child.has_inherited_group?(@members)
      assert @child.group_is_inherited?(@members)
      assert_empty @home.inherited_groups
      assert_equal [@parent], @members.pages.to_a
      @child.groups << @members
      refute Page.find(@child.id).group_is_inherited?(@members), "its own group too"
    end

    test "the reader_access tag lists the page's groups with those above" do
      @child.parts.first.update!(content: "<r:reader_access><r:groups:each><r:group:name /> </r:groups:each></r:reader_access>")
      assert_match "Members", Page.find(@child.id).render
    end

    test "a group's home page" do
      @council.update!(homepage: @news)
      assert_equal @council, @news.reload.homegroup
    end
  end
end
