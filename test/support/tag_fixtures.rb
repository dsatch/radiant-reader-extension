# Readers, groups, messages and pages for the tag tests, with the
# database's ordering, limits and paging, shared by the old tags (run in
# a separate Ruby) and the port, so both see the same data.
module TagFixtures
  class Record
    def initialize(attrs) = @attrs = attrs
    def id = @attrs[:id]
    def activated? = @attrs[:activated]
    def [](key) = @attrs[key]

    def method_missing(name, *args) = @attrs.key?(name) ? @attrs[name] : super
    def respond_to_missing?(name, include_private = false) = @attrs.key?(name) || super
  end

  class PagedList < Array
    attr_accessor :total_pages
  end

  NASTY = ["Cy <b>Dee</b> & \"co\"", "Cy <b>", "Dee</b> & \"co\"", "<i>Dee</i>", "<script>x</script>", "p<w>&d",
           "cy&dee@x.nz", "1 <Lane>", "Dee & Co"].freeze

  READERS = [
    { id: 1, name: "Ann Bee", forename: "Ann", surname: "Bee", nickname: "Annie", preferred_name: "Ann Bee",
      preferred_informal_name: "Annie", email: "ann@x.nz", description: "Grows totara", login: "ann", honorific: "Dr",
      post_line1: "1 Main St", post_line2: "", post_city: "Wellington", post_province: nil, postcode: "6011",
      post_country: "New Zealand", post_organisation: "Bee Ltd", phone: "04 111", mobile: nil, activated: true,
      clear_password: nil, perishable_token: "tok1", group_ids: [10] },
    { id: 2, name: NASTY[0], forename: NASTY[1], surname: NASTY[2], nickname: NASTY[3], preferred_name: NASTY[0],
      preferred_informal_name: NASTY[3], email: NASTY[6], description: NASTY[4], login: "cy", honorific: nil,
      post_line1: NASTY[7], post_line2: nil, post_city: nil, post_province: nil, postcode: nil, post_country: nil,
      post_organisation: NASTY[8], phone: nil, mobile: "021", activated: false, clear_password: NASTY[5],
      perishable_token: "tok2", group_ids: [10, 11] },
    { id: 3, name: "Al Zed", forename: "Al", surname: "Zed", nickname: nil, preferred_name: "Al Zed",
      preferred_informal_name: "Al", email: "al@x.nz", description: nil, login: "al", honorific: "Mr",
      post_line1: "2 Hill Rd", post_line2: "Flat 2", post_city: "Dunedin", post_province: "Otago", postcode: "9016",
      post_country: "New Zealand", post_organisation: "", phone: nil, mobile: nil, activated: true,
      clear_password: "secret", perishable_token: "tok3", group_ids: [11] },
    { id: 4, name: "Bo Ray", forename: "Bo", surname: "Ray", nickname: nil, preferred_name: "Bo Ray",
      preferred_informal_name: "Bo", email: "bo@x.nz", description: nil, login: nil, honorific: nil,
      post_line1: nil, post_line2: nil, post_city: nil, post_province: nil, postcode: nil, post_country: nil,
      post_organisation: nil, phone: nil, mobile: nil, activated: false, clear_password: "", perishable_token: nil,
      group_ids: [] }
  ].freeze

  GROUPS = [
    { id: 10, name: "Members", description: "All members", position: 2, parent_id: nil, homepage_id: 100 },
    { id: 11, name: "Waikato", description: "A branch", position: 3, parent_id: 10, homepage_id: nil },
    { id: 12, name: "Bay", description: nil, position: 3, parent_id: 10, homepage_id: 102 },
    { id: 13, name: "Aardvark", description: "", position: 1, parent_id: 10, homepage_id: nil }
  ].freeze
  GROUP_COLUMNS = %w[id name description position parent_id homepage_id].freeze
  READER_COLUMNS = %w[id name forename surname email login honorific post_city postcode].freeze

  MESSAGES = [
    { id: 1, subject: "News", filtered_body: "<p>News</p>", function_id: nil, status_id: 100, group_ids: [10] },
    { id: 2, subject: "Draft", filtered_body: "<p>D</p>", function_id: nil, status_id: 1, group_ids: [10] },
    { id: 3, subject: "Welcome", filtered_body: "<p>W</p>", function_id: "welcome", status_id: 100, group_ids: [10] },
    { id: 4, subject: "Hidden", filtered_body: "<p>H</p>", function_id: "", status_id: 101, group_ids: [10] },
    { id: 5, subject: "Branch news", filtered_body: "<p>B</p>", function_id: nil, status_id: 100, group_ids: [11] }
  ].freeze

  SITE = { name: "STNZ", url: "stnz.org.nz" }.freeze
  # kind: page, rails, reader (a ReaderPage) or message (an email).
  PAGES = {
    "home" => { id: 100, url: "/members/", kind: "page", cache: true, own: [10], parent: nil },
    "inner" => { id: 101, url: "/members/inner/", kind: "page", cache: false, own: [], parent: "home" },
    "deep" => { id: 102, url: "/members/inner/deep/", kind: "page", cache: false, own: [11], parent: "inner" },
    "open" => { id: 103, url: "/open/", kind: "page", cache: false, own: [], parent: nil },
    "cached" => { id: 104, url: "/cached/", kind: "page", cache: true, own: [], parent: nil },
    "rails" => { id: 105, url: "/rails/", kind: "rails", cache: true, own: [], parent: nil },
    "directory" => { id: 106, url: "/directory/", kind: "reader", cache: false, reader: nil, visible: [1, 2, 3],
                     visible_groups: [10, 11] },
    "profile" => { id: 107, url: "/directory/", kind: "reader", cache: false, reader: 3, visible: [1, 3],
                   visible_groups: [10] },
    "email" => { id: 108, url: "/", kind: "message", cache: false, own: [], parent: nil,
                 mailer: { site: SITE, host: "www.stnz.org.nz", reader: 2, group: 11, sender: "STNZ office",
                           reply_to: "office@stnz.nz" } },
    "email2" => { id: 109, url: "/", kind: "message", cache: false, own: [], parent: nil,
                  mailer: { site: SITE, host: "www.stnz.org.nz", reader: 1, group: nil, sender: "Jo",
                            reply_to: "jo@x.nz" } },
    "email3" => { id: 111, url: "/", kind: "message", cache: false, own: [], parent: nil,
                  mailer: { site: SITE, host: "h", reader: 4, group: nil, sender: nil, reply_to: nil } },
    "email_nobody" => { id: 110, url: "/", kind: "message", cache: false, own: [], parent: nil,
                        mailer: { site: nil, host: "h", reader: nil, group: nil, sender: nil, reply_to: nil } }
  }.freeze

  class World
    attr_reader :readers, :groups, :messages, :pages

    # make_page: builds a page object for a kind; it's then given the
    # page's methods.
    def initialize(make_page)
      @readers = READERS.map { Record.new(_1) }
      @messages = MESSAGES.map { Record.new(_1) }
      @pages = {}
      PAGES.each { |key, spec| @pages[key] = make_page.call(spec[:kind]) }
      @groups = GROUPS.map do |g|
        home = PAGES.find { |_, p| p[:id] == g[:homepage_id] }&.first
        Record.new(g.merge(homepage: home && @pages[home], url: home && PAGES[home][:url],
                           messages: @messages.select { _1.group_ids.include?(g[:id]) }))
      end
      PAGES.each { |key, spec| decorate(@pages[key], key, spec) }
    end

    def reader(id) = @readers.find { _1.id == id }
    def group(id) = @groups.find { _1.id == id }
    def group_by_name(name) = @groups.find { _1.name == name }
    def children(group) = @groups.select { _1.parent_id == group.id }

    # A page's own groups, then each parent page's.
    def chain(key)
      spec = PAGES[key]
      return [spec[:visible_groups].map { group(_1) }] if spec[:kind] == "reader"

      own = spec[:own].map { group(_1) }
      spec[:parent] ? [own] + chain(spec[:parent]) : [own]
    end

    def decorate(page, key, spec)
      world = self
      page.define_singleton_method(:key) { key }
      page.define_singleton_method(:id) { spec[:id] }
      page.define_singleton_method(:url) { spec[:url] }
      page.define_singleton_method(:cache?) { spec[:cache] }
      page.define_singleton_method(:homegroup) { world.groups.find { _1.homepage_id == spec[:id] } }
      if spec[:kind] == "reader"
        page.define_singleton_method(:reader) { spec[:reader] && world.reader(spec[:reader]) }
        page.define_singleton_method(:readers) { world.readers.select { spec[:visible].include?(_1.id) } }
      end
      return unless (m = spec[:mailer])

      vars = { :@site => m[:site], :@host => m[:host], :@reader => m[:reader] && reader(m[:reader]),
               :@group => m[:group] && group(m[:group]), :@sender => m[:sender], :@reply_to => m[:reply_to],
               :@message => nil }
      page.define_singleton_method(:mailer_vars) { vars }
    end

    # The database's ORDER BY: unknown columns and directions fail, as
    # MySQL does; NULLs sort first.
    def self.sort(records, order, columns)
      by, direction = order.split
      raise "Mysql::Error: Unknown column '#{by}' in 'order clause'" unless columns.include?(by)
      raise "Mysql::Error: You have an error in your SQL syntax near '#{direction}'" unless %w[ASC DESC].include?(direction)

      sorted = records.each_with_index.sort_by { |r, i| [r[by.to_sym].nil? ? 0 : 1, r[by.to_sym].to_s, i] }.map(&:first)
      direction == "DESC" ? sorted.reverse : sorted
    end

    def self.limit(records, limit, offset)
      records = records.drop(offset.to_i) if offset
      limit ? records.first(limit.to_i) : records
    end

    def self.paginate(records, page:, per_page:)
      per = per_page.to_i
      list = PagedList.new(records.drop((page.to_i - 1) * per).first(per))
      list.total_pages = [(records.size + per - 1) / per, 1].max
      list
    end

    def self.url(route, *args, **options)
      parts = args.map { |a| a.respond_to?(:subject) ? "M#{a.id}" : "R#{a.id}" }
      parts += options.sort_by { |k, _| k.to_s }.map { |k, v| "#{k}=#{v}" }
      "URL(#{([route] + parts).join(';')})"
    end

    def self.t(key, **values) = "T(#{([key] + values.sort_by { |k, _| k.to_s }.map { |k, v| "#{k}=#{v}" }).join(';')})"

    # Rails' strip_tags, near enough for these tests: both sides use it.
    def self.strip_tags(html) = html.gsub(/<[^>]*>/, "")
  end

  PAGINATION = { page: 1, per_page: 20 }.freeze
end
