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

    test "Available Tags has the tags' help, and Radiant's own for r:site if it has any" do
      TagHelp::ALL.each_key { assert ::Page.tag_descriptions[_1].present?, _1 }
      assert_includes ::Page.tag_descriptions["reader:postal_address"], "newline"
      assert_match(/children/, ::Page.tag_descriptions["children:each"])
    end

    test "as the help says, a reader or group can be chosen, on any page" do
      members = Group.find_by!(name: "Members")
      members.update!(description: "All of us", homepage: @area)
      @home.parts.create!(name: "body", content: <<~RADIUS)
        <p id="reader"><r:reader id="#{@ann.id}"><r:name /></r:reader></p>
        <p id="if"><r:if_reader>in</r:if_reader><r:unless_reader>out</r:unless_reader></p>
        <p id="group"><r:group name="Members"><r:description /> <r:url /> <r:homepage><r:title /></r:homepage></r:group></p>
      RADIUS
      sign_in
      get "/"
      assert_select "#reader", "Ann Smith"
      assert_select "#if", "out"
      assert_select "#group", "All of us /members/ Members"
    end

    test "links and images in an email are given the site's address" do
      html = ->(host, text) do
        Radiant::Config["site.host"] = host
        page = MessagePage.new
        page.build_parts_from_hash!(body: "<r:absolutize_relative_links>#{text}</r:absolutize_relative_links>")
        page.mailer_vars = {}
        page.render
      end
      given = %(<a href="/news">N</a><a class="x" href='members/list?a=1'>M</a><img src="/a b.png"><td>cell</td>)
      assert_equal %(<a href="http://www.example.nz/news">N</a><a class="x" href='http://www.example.nz/members/list?a=1'>M</a>) +
                   %(<img src="http://www.example.nz/a b.png"><td>cell</td>), html.("www.example.nz", given)
      assert_equal %(<a href="https://www.example.nz/news">N</a>), html.("https://www.example.nz/", %(<a href="/news">N</a>))
      assert_equal %(<img src="https://cdn.example.com/a.png">), html.("https://www.example.nz", %(<img src="//cdn.example.com/a.png">))
      same = %(<a href="https://a.nz/b">A</a><a href="mailto:a@b.nz">B</a><a href="#top">C</a><a href="tel:123">D</a><img src="cid:logo">)
      assert_equal same, html.("www.example.nz", same)
    end
  end
end
