require "rails/test_helper"
require_relative "../support/reader_pages"

module RadiantReader
  # The reader's tags on site pages, in real requests: the reader signed
  # in, links on the site's address, and reader lists with their pages.
  # Found by trying the pages in a browser (20 Dec 2026): until then the
  # tags only ran in email, so nobody was ever signed in for them and
  # r:reader_welcome stopped any page using it.
  class SiteTagsTest < ActionDispatch::IntegrationTest
    include ReaderPages

    SITE_LAYOUT = <<~RADIUS.freeze
      <div id="welcome"><r:reader_welcome /></div>
      <div id="me"><r:reader><r:name /></r:reader></div>
      <div id="body"><r:content /></div>
    RADIUS

    setup do
      layout = Layout.create!(name: "Site", content: SITE_LAYOUT)
      published = Status[:published].id
      @home = Page.create!(title: "Home", slug: "/", breadcrumb: "Home", status_id: published, layout:)
      @members = Group.create!(name: "Members")
      @members.admit(@ann)
      @area = Page.create!(title: "Members", slug: "members", breadcrumb: "Members", status_id: published, parent: @home)
      @area.parts.create!(name: "body", content: "Members only.")
      @area.groups << @members
    end

    def page_with(body, slug: "list")
      Page.create!(title: slug, slug:, breadcrumb: slug, status_id: Status[:published].id, parent: @area).tap do
        _1.parts.create!(name: "body", content: body)
      end
    end

    test "a signed-in reader is greeted, with links on the site's address" do
      sign_in
      get "/members/"
      assert_response :success
      assert_select "#welcome .greeting", "Hello annie"
      assert_select "#welcome a[href='http://www.example.com/account']", "Dashboard"
      assert_select "#welcome a[href='http://www.example.com/directory']"
      assert_select "#welcome a[href='/account/logout']"
      assert_select "#me", "Ann Smith"
    end

    test "on an account page, a reader who isn't signed in is asked to log in" do
      Radiant::Config["reader.layout"] = "Site"
      get "/account/login"
      assert_response :success
      assert_select "#welcome a[href='http://www.example.com/account/login']"
      assert_select "#me", ""
    end

    test "on an account page, the signed-in reader is greeted" do
      Radiant::Config["reader.layout"] = "Site"
      sign_in
      get "/account"
      assert_response :success
      assert_select "#welcome .greeting", "Hello annie"
    end

    test "a cached page leaves the greeting to the page's script, as before" do
      sign_in
      get "/"
      assert_response :success
      assert_select "#welcome div.remote_controls"
      assert_select "#me", "", "nobody is shown on a page every reader is served"
    end

    test "the reader's stylesheet and script are served from the gem (20 Dec 2026)" do
      page_with("<r:reader_css /><r:reader_js />", slug: "assets")
      sign_in
      get "/members/assets/"
      css = css_select("link[rel=stylesheet]").first["href"]
      js = css_select("script").first["src"]
      assert_match %r{\A/assets/reader-\h+\.css\z}, css
      assert_match %r{\A/assets/reader-\h+\.js\z}, js
      get css
      assert_response :success
      assert_match "form.friendly div.hidden, form.friendly div.innocuous { display: none; }", response.body, "the spam trap is hidden"
      assert_match %r{url\("/assets/furniture/vcard-16x16-\h+\.png"\)}, response.body, "its pictures are found"
      get js
      assert_response :success
      %w[div.notice,\ div.error a.toggle a.remotecontent].each do |selector|
        assert_includes response.body, %(document.querySelectorAll("#{selector.delete("\\")}")), "it finds #{selector}"
      end
    end

    test "readers are listed, in a group, ordered and limited" do
      @members.admit(@bo)
      Reader.create!(name: "Cy Ng", email: "cy@example.nz", password: "Totara99", password_confirmation: "Totara99")
      page_with(%(<r:readers:each by="name" order="desc"><p class="all"><r:reader:name /></p></r:readers:each>) +
                %(<r:readers:each group="Members"><p class="members"><r:reader:name /></p></r:readers:each>) +
                %(<r:readers:each limit="1" offset="1"><p class="second"><r:reader:name /></p></r:readers:each>))
      sign_in
      get "/members/list/"
      assert_response :success
      assert_equal ["Cy Ng", "Bo Li", "Ann Smith"], css_select("p.all").map(&:text)
      assert_equal ["Ann Smith", "Bo Li"], css_select("p.members").map(&:text)
      assert_equal ["Bo Li"], css_select("p.second").map(&:text)
    end

    test "a paginated list shows a page at a time, with links to the others" do
      Reader.create!(name: "Cy Ng", email: "cy@example.nz", password: "Totara99", password_confirmation: "Totara99")
      page_with(%(<r:readers:each paginated="true" per_page="2"><p class="r"><r:reader:name /></p></r:readers:each>))
      sign_in
      get "/members/list/"
      assert_equal ["Ann Smith", "Bo Li"], css_select("p.r").map(&:text)
      assert_select "a[href*='page=2']"
      get "/members/list/", params: { page: 2 }
      assert_equal ["Cy Ng"], css_select("p.r").map(&:text)
    end
  end
end
