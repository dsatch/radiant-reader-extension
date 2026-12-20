require "rails/test_helper"
require_relative "../support/reader_pages"

module RadiantReader
  # The reader's additions to Radiant's page screens: the page tree's
  # Access column, compared with copies of the old Haml partials, and the
  # page form's Access link and groups popup, whose ticks save with the
  # page (the popup as decided for messages, 19 Dec 2026). Pages rendered
  # from Rails views are never cached, as before.
  class PageEditTest < ActionDispatch::IntegrationTest
    include ReaderPages

    setup do
      User.create!(name: "Admin", login: "admin", email: "admin@example.nz", password: "password",
                   password_confirmation: "password", admin: true)
      layout = Layout.create!(name: "Plain", content: "<r:content />")
      published = Status[:published].id
      @home = Page.create!(title: "Home", slug: "/", breadcrumb: "Home", status_id: published, layout:)
      @about = Page.create!(title: "About", slug: "about", breadcrumb: "About", status_id: published, parent: @home)
      @minutes = Page.create!(title: "Minutes", slug: "minutes", breadcrumb: "Minutes", status_id: published, parent: @home)
      @growers = Group.create!(name: "Tree Growers")
      @council = Group.create!(name: "Council")
      @minutes.groups << @growers << @council
    end

    def admin_sign_in
      post "/admin/login", params: { username_or_email: "admin", password: "password" }
      follow_redirect!
    end

    test "the page tree's Access column is the same as before" do
      assert_same_page(*both_ways do
        admin_sign_in
        get "/admin/pages"
      end)
      assert_select "th.access", "Access"
      assert_equal %w[name status access actions], css_select("thead th").map { _1["class"] }
      assert_select "tr#page_#{@home.id} td.access", "Open"
      assert_select "tr#page_#{@minutes.id} td.access span.access.draft_status[title=?]", "only visible to Tree Growers and Council",
                    text: "Restricted"
    end

    test "a page restricted by the pages above it shows as restricted, saying why (Dean, 21 Dec 2026)" do
      published = Status[:published].id
      agenda = Page.create!(title: "Agenda", slug: "agenda", breadcrumb: "Agenda", status_id: published, parent: @minutes)
      board = Page.create!(title: "Board", slug: "board", breadcrumb: "Board", status_id: published, parent: agenda)
      board.groups << Group.create!(name: "Board")
      notes = Page.create!(title: "Notes", slug: "notes", breadcrumb: "Notes", status_id: published, parent: board)
      admin_sign_in
      cookies[:expanded_rows] = [@home, @minutes, agenda, board].map(&:id).join(",")
      get "/admin/pages"
      assert_select "tr#page_#{agenda.id} td.access span.access.draft_status.inherited[title=?]",
                    "only visible to readers in Tree Growers or Council, from the pages above", text: "Restricted"
      assert_select "tr#page_#{board.id} td.access span.access.draft_status:not(.inherited)[title=?]",
                    "only visible to Board, within Tree Growers or Council, from the pages above", text: "Restricted"
      assert_select "tr#page_#{notes.id} td.access span[title=?]",
                    "only visible to readers in Board and Tree Growers or Council, from the pages above"
      get "/admin/pages/#{agenda.id}/edit"
      assert_select "form#edit_page a#group_status_flag.restricted[data-inherited=true][title=?]",
                    "only visible to readers in Tree Growers or Council, from the pages above", text: "Restricted"
      assert_select "#groups_popup input[name='page[group_ids][]'][checked]", 0, "the page's own groups stay unticked"
      get "/admin/pages/#{@minutes.id}/edit"
      assert_select "form#edit_page a#group_status_flag.restricted:not([data-inherited]):not([title])", "Restricted"
    end

    test "a page's children have the column too" do
      admin_sign_in
      get "/admin/pages/#{@home.id}/children", params: { level: 1 }
      assert_select "tr#page_#{@about.id} td.access", "Open"
      assert_select "tr#page_#{@minutes.id} td.access", /Restricted/
    end

    test "the page form shows who can see the page, and its groups are ticked in the popup" do
      admin_sign_in
      get "/admin/pages/#{@minutes.id}/edit"
      assert_select "form#edit_page" do
        assert_select "a#group_status_flag.restricted[href='#groups_popup'][data-action='popup#open']", "Restricted"
        assert_select "input[type=hidden][name='page[group_ids][]'][value='']", 1
        assert_select "#groups_popup input[name='page[group_ids][]'][checked][value=?]", @growers.id.to_s
        assert_select "#groups_popup input[name='page[group_ids][]'][checked][value=?]", @council.id.to_s
      end
      get "/admin/pages/#{@about.id}/edit"
      assert_select "form#edit_page a#group_status_flag.unrestricted", "Open"
      assert_select "#groups_popup input[name='page[group_ids][]'][checked]", 0
    end

    test "the page's groups save with the page, and unticking them all opens it" do
      admin_sign_in
      put "/admin/pages/#{@about.id}", params: { page: { title: "About us", group_ids: ["", @council.id] } }
      assert_equal "About us", @about.reload.title
      assert_equal [@council], @about.groups.to_a
      put "/admin/pages/#{@about.id}", params: { page: { title: "About us", group_ids: [""] } }
      assert_empty @about.reload.groups
      assert @about.reader_visible?
    end

    test "a new page can be given groups" do
      admin_sign_in
      get "/admin/pages/#{@home.id}/children/new"
      assert_select "#groups_popup input[name='page[group_ids][]']", 2
      post "/admin/pages/#{@home.id}/children",
           params: { page: { title: "Notes", slug: "notes", breadcrumb: "Notes", group_ids: ["", @growers.id] } }
      assert_equal [@growers], Page.find_by!(slug: "notes").groups.to_a
    end

    test "without any groups, the page form has no Access link" do
      Permission.delete_all
      Group.delete_all
      admin_sign_in
      get "/admin/pages/#{@about.id}/edit"
      assert_select "#group_status_flag", 0
      assert_select "#groups_popup", 0
    end

    test "the additions are made once, however often the reader's setup runs" do
      3.times { Regions.install }
      admin = Radiant::AdminUI.instance
      assert_equal 1, admin.page.edit.layout.count("radiant_reader/admin/groups/edit_access")
      assert_equal %w[title_column status_column radiant_reader/admin/pages/groups_column actions_column],
                   admin.page.index.node
      assert_equal 1, admin.page.index.sitemap_head.count("radiant_reader/admin/pages/groups_column_header")
    end

    test "a page from a Rails view is never cached" do
      assert_operator ::RailsPage, :<, GroupedRailsPage
      refute ::RailsPage.new.cache?
      assert @about.cache?, "other pages still are"
    end
  end
end
