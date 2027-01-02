require "erb"

module RadiantReader
  # The reader extension's Radius tags, moved from lib/reader_tags.rb,
  # lib/group_tags.rb and lib/message_tags.rb with every tag and
  # attribute kept, so pages and email messages using them keep working.
  #
  # Each tag is a block taking Radius's tag binding, as before. define_on
  # adds them to a Radius::Context; the engine adds them to Radiant's
  # pages. What the tags need from Rails comes from tag.globals.reader_env,
  # a TagEnvironment, which the engine sets. It answers:
  #
  # - current_reader: the reader signed in, or nil;
  # - find_reader(id), find_group(id:) and find_group(name:);
  # - all_readers and query_readers(readers, group:, order:, limit:,
  #   offset:): readers, in a group if given, ordered and limited;
  # - pagination_parameters, paginate(readers, options) (giving a list
  #   with total_pages) and all(readers);
  # - reader_columns and group_columns: the tables' column names;
  # - subgroups(group, order:) and group_messages(group);
  # - page_group_chain(page): the page's groups, then each parent page's,
  #   up to the top, as lists (on a ReaderPage, the groups the reader can
  #   see, as one list, as before);
  # - radiant_tag(name, tag): Radiant's own tag of that name, which a
  #   reader tag replaced (r:site, outside email);
  # - site_address: the site's address, such as http://www.example.org;
  # - asset_path(name): the address of one of the gem's assets;
  # - rails_page?(page), allow_registration?, strip_tags(html),
  #   t(key, **values), warn(message) and url(route, *args, **options),
  #   with the old route names, such as url(:reader_login_url, host: h).
  #
  # Pages and readers are passed as they are: a page answers cache?,
  # homegroup, and on a ReaderPage reader and readers; an email's page
  # answers mailer_vars, the email's variables (:@site, :@host, :@reader,
  # :@group, :@sender, :@reply_to).
  #
  # Unchanged apart from these, decided by Dean Satchell on 16 and
  # 17 December 2026, each marked "Fix" or "Change":
  #
  # - reader-entered fields are escaped;
  # - r:reader_access lists inherited groups, as pages now inherit them;
  # - r:sender:name and r:sender:address show the sender (they were
  #   always blank);
  # - r:readers:each group="..." lists that group's readers (it always
  #   failed);
  # - r:truncated defaults to 30 words (it showed everything), and keeps a
  #   space between paragraphs (2 January 2027).
  #
  # r:absolutize_relative_links came later (23 December 2026), from NZFFA's
  # own extension, since it's for emails.
  #
  # And two that need no decision: the looping tags join their results,
  # as Radiant's own do (three returned the list itself, which Ruby 1.9
  # and later print in brackets and quotes); and r:readers:each checks
  # its by and order attributes, as r:group:subgroups:each does.
  module Tags
    class TagError < StandardError; end

    READER_FIELDS = %i[name forename surname nickname preferred_name preferred_informal_name email description login
                       honorific post_city post_country post_province postcode post_line1 post_line2 phone mobile].freeze
    RECIPIENT_FIELDS = %i[name forename nickname preferred_name preferred_informal_name surname email description
                          honorific].freeze
    GROUP_FIELDS = %i[name description url].freeze

    DEFINITIONS = {}
    # Old names that render their replacement.
    DEPRECATED = { "truncate" => "truncated", "recipient:edit_url" => "recipient:edit_preferences_url" }.freeze

    def self.tag(name, &block) = DEFINITIONS[name] = block

    # Adds every tag to a Radius::Context.
    def self.define_on(context)
      DEFINITIONS.each { |name, block| context.define_tag(name, &block) }
      DEPRECATED.each do |name, substitute|
        context.define_tag(name) do |tag|
          env(tag).warn("Deprecated radius tag <r:#{name}> Please use <r:#{substitute}> instead.")
          tag.render(substitute, tag.attr.dup, &tag.block)
        end
      end
    end

    def self.names = (DEFINITIONS.keys + DEPRECATED.keys).sort

    # Renders one tag, as define_on does.
    def self.call(name, tag)
      if (block = DEFINITIONS[name])
        block.call(tag)
      else
        substitute = DEPRECATED.fetch(name)
        env(tag).warn("Deprecated radius tag <r:#{name}> Please use <r:#{substitute}> instead.")
        tag.render(substitute, tag.attr.dup, &tag.block)
      end
    end

    # Adds every tag to a Radiant page class, as Radiant's docs say an
    # extension should: each becomes a "tag:name" method, which Radiant's
    # PageContext finds. env_for(page) gives the page's TagEnvironment.
    # Their help goes under Available Tags, except where Radiant has its
    # own for the tag (r:site).
    def self.define_on_page(page_class, &env_for)
      page_class.tag_descriptions.reverse_merge!(TagHelp::ALL)
      names.each do |name|
        page_class.send(:define_method, "tag:#{name}") do |tag|
          tag.globals.reader_env ||= env_for.call(self)
          RadiantReader::Tags.call(name, tag)
        end
      end
    end

    def self.env(tag) = tag.globals.reader_env

    # Fix: what a reader typed shows as typed. nil stays nil, as the tags
    # below test for it.
    def self.escape(value) = value.nil? ? nil : ERB::Util.html_escape(value.to_s)

    def self.blank?(value) = Accounts.blank?(value)

    def self.mailer_vars(tag)
      page = tag.globals.page
      page.mailer_vars if page.respond_to?(:mailer_vars)
    end

    def self.join(results) = results.join

    # The reader a page is about: the one named by id, the ReaderPage's,
    # or, on an uncached page, the one signed in.
    def self.get_reader(tag)
      page = tag.locals.page
      if tag.attr["id"]
        env(tag).find_reader(tag.attr["id"].to_i)
      elsif page.respond_to?(:reader)
        page.reader
      elsif !page.cache?
        env(tag).current_reader
      end
    end

    def self.order(tag, columns, default_by, default_order)
      attr = tag.attr
      by = (attr["by"] || default_by).strip
      order = (attr["order"] || default_order).strip
      raise TagError, "`by' attribute of `each' tag must be set to a valid field name" unless columns.include?(by)
      raise TagError, %(`order' attribute of `each' tag must be set to either "asc" or "desc") unless order =~ /^(asc|desc)$/i

      "#{by} #{$1.upcase}"
    end

    def self.get_readers(tag)
      e = env(tag)
      page = tag.locals.page
      readers = page.respond_to?(:reader) ? page.readers : e.all_readers
      # Fix: the group attribute takes a group's id or name.
      if (name = tag.attr["group"])
        group = name =~ /\A\d+\z/ ? e.find_group(id: name) : e.find_group(name: name)
        raise TagError, "r:readers:each: no group #{name}" unless group
      end
      e.query_readers(readers, group:, order: order(tag, e.reader_columns, "name", "ASC"),
                               limit: tag.attr["limit"], offset: tag.attr["offset"])
    end

    def self.pagination_find_options(tag)
      return false unless tag.attr["paginated"] == "true"

      env(tag).pagination_parameters.merge(tag.attr.slice("per_page").transform_keys(&:to_sym))
    end

    # The reader helper's truncate_words.
    def self.truncate_words(text, length:, omission:)
      return "" if blank?(text)

      words = text.split
      omission = "" unless words.size > length
      words[0..(length - 1)].join(" ") + omission
    end

    # Paragraphs, list items and the like, which are on lines of their own.
    # With their tags removed, the words either side would run together, so
    # there's a space where there wasn't one.
    BLOCK = %r{</?(?:address|article|aside|blockquote|br|dd|div|dl|dt|fieldset|figcaption|figure|footer|form|h[1-6]|header|hr|li|main|nav|ol|p|pre|section|table|tbody|td|tfoot|th|thead|tr|ul)\b}i
    def self.part_blocks(html)
      html.gsub(/([^\s<>])((?:<[^<>]*>)+)(?=[^\s<])/) { $2.match?(BLOCK) ? "#{$1}#{$2} " : $& }
    end

    # Rails 2.3's truncate, counting the omission's characters.
    def self.truncate(text, length:, omission:)
      cut = length - omission.length
      text.length > length ? text[0...cut] + omission : text
    end

    def self.groups_listed(tag) = env(tag).page_group_chain(tag.locals.page).flatten.uniq

    # The gem's stylesheet and script, at the addresses the site's asset
    # server gives them (the old ones were copied into the site's public
    # folder, at /stylesheets/reader.css and /javascripts/reader.js).
    tag("reader_css") { |tag| %(<link rel="stylesheet" href="#{env(tag).asset_path('reader.css')}" media="all" />) }
    tag("reader_js") { |tag| %(<script type="text/javascript" src="#{env(tag).asset_path('reader.js')}"></script>) }

    tag("readers", &:expand)
    tag "readers:each" do |tag|
      tag.locals.readers = get_readers(tag)
      env(tag).warn "readers:each: tlr has #{tag.locals.readers.size} readers"
      tag.render("reader_list", tag.attr.dup, &tag.block)
    end

    tag "reader_list" do |tag|
      raise TagError, "r:reader_list: no readers to list" unless tag.locals.readers

      e = env(tag)
      result = []
      paging = pagination_find_options(tag)
      readers = paging ? e.paginate(tag.locals.readers, paging) : e.all(tag.locals.readers)
      readers.each do |reader|
        tag.locals.reader = reader
        result << tag.expand
      end
      if paging && readers.total_pages > 1
        tag.locals.paginated_list = readers
        result << tag.render("pagination", tag.attr.dup)
      end
      join(result)
    end

    tag("reader") { |tag| tag.expand if tag.locals.reader ||= get_reader(tag) }

    READER_FIELDS.each do |field|
      tag("reader:#{field}") { |tag| escape(tag.locals.reader.public_send(field)) if tag.locals.reader }
    end

    tag("reader:organisation") { |tag| escape(tag.locals.reader.post_organisation) if tag.locals.reader }
    tag("reader:if_organisation") { |tag| tag.expand unless blank?(tag.locals.reader.post_organisation) }
    tag("reader:unless_organisation") { |tag| tag.expand if blank?(tag.locals.reader.post_organisation) }

    # Radius gives each field as text, so a missing first line, city,
    # postcode or country leaves an empty line.
    tag "reader:postal_address" do |tag|
      if tag.locals.reader
        newline = tag.attr["newline"] || "\n"
        line2 = tag.render("reader:post_line2")
        province = tag.render("reader:post_province")
        tag.render("reader:post_line1") + newline +
          (blank?(line2) ? "" : line2 + newline) +
          tag.render("reader:post_city") + newline +
          tag.render("reader:postcode") + newline +
          (blank?(province) ? "" : province + newline) +
          tag.render("reader:post_country")
      end
    end

    tag("reader:controls") { |tag| tag.render("reader_welcome") }

    tag "reader_welcome" do |tag|
      e = env(tag)
      page = tag.locals.page
      if page.cache? && !e.rails_page?(page)
        %(<div class="remote_controls"></div>)
      elsif (tag.locals.reader = e.current_reader)
        reader = tag.locals.reader
        welcome = %(<span class="greeting">#{e.t('reader_extension.navigation.greeting', name: escape(reader.preferred_informal_name))}</span>. )
        if reader.activated?
          welcome << %{
#{e.t('reader_extension.not_you')} <a href="#{e.url(:reader_logout_path)}">#{e.t('reader_extension.navigation.log_out')}</a>.
<br />
<a href="#{e.url(:reader_dashboard_url)}">#{e.t('reader_extension.navigation.dashboard')}</a> |
<a href="#{e.url(:reader_index_url)}">#{e.t('reader_extension.navigation.directory')}</a> |
<a href="#{e.url(:reader_account_url)}">#{e.t('reader_extension.navigation.account')}</a> |
<a href="#{e.url(:reader_edit_profile_url)}">#{e.t('reader_extension.navigation.profile')}</a>
        }
        else
          welcome << e.t("reader_extension.navigation.activate")
        end
        %(<div class="controls"><p>) + welcome + %(</p></div>)
      else
        # Fix: the old key, navigation.welcome_please_log_in, didn't exist,
        # and nothing showed without registration (Dean, 19 Dec 2026).
        greeting = e.allow_registration? ? "welcome_please_log_in" : "welcome_please_log_in_only"
        %(<div class="controls"><p>#{e.t("reader_extension.#{greeting}", login_url: e.url(:reader_login_url), register_url: e.url(:registration_url))}</p></div>)
      end
    end

    # Fix: the groups include those of the pages above, each once.
    tag "reader_access" do |tag|
      groups = groups_listed(tag)
      if groups.any?
        tag.double? ? tag.expand : groups.map(&:name).join(",")
      else
        tag.attr["unrestricted_string"] || "unrestricted"
      end
    end
    tag("reader_access:groups", &:expand)
    tag "reader_access:groups:each" do |tag|
      join(groups_listed(tag).map do |group|
        tag.locals.group = group
        tag.expand
      end)
    end

    tag("if_reader") { |tag| tag.expand if get_reader(tag) }
    tag("unless_reader") { |tag| tag.expand unless get_reader(tag) }

    # Fix: with no words, chars or length, 30 words, the reader helper's
    # default; the old tag showed all the text with the omission added.
    tag "truncated" do |tag|
      content = tag.expand
      words = tag.attr["words"] || tag.attr["length"]
      omission = tag.attr["omission"] || "&hellip;"
      content = env(tag).strip_tags(part_blocks(content)) unless tag.attr["allow_html"] == "true"
      if tag.attr["chars"]
        truncate(content, length: tag.attr["chars"].to_i, omission:)
      else
        truncate_words(content, length: words ? words.to_i : 30, omission:)
      end
    end

    tag "group" do |tag|
      e = env(tag)
      vars = mailer_vars(tag)
      if tag.attr["id"]
        tag.locals.group = e.find_group(id: tag.attr["id"])
      elsif tag.attr["name"]
        tag.locals.group = e.find_group(name: tag.attr["name"])
      elsif vars
        tag.locals.group = vars[:@group]
      end
      tag.locals.group ||= tag.locals.page.homegroup
      tag.expand if tag.locals.group
    end

    GROUP_FIELDS.each { |field| tag("group:#{field}") { |tag| tag.locals.group.public_send(field) } }

    tag("group:homepage") { |tag| tag.expand if (tag.locals.page = tag.locals.group.homepage) }

    def self.group_messages(tag)
      env(tag).group_messages(tag.locals.group).select do |m|
        Messages.ordinary_listed?(m.function_id) && Messages.published_listed?(m.status_id)
      end
    end

    tag("group:if_messages") { |tag| tag.expand if group_messages(tag).any? }
    tag("group:unless_messages") { |tag| tag.expand unless group_messages(tag).any? }
    tag "group:messages" do |tag|
      tag.locals.messages = group_messages(tag)
      tag.expand
    end
    tag "group:messages:each" do |tag|
      join(tag.locals.messages.map do |message|
        tag.locals.message = message
        tag.expand
      end)
    end

    tag("group:subgroups", &:expand)
    tag "group:subgroups:each" do |tag|
      e = env(tag)
      join(e.subgroups(tag.locals.group, order: order(tag, e.group_columns, "position", "asc")).map do |group|
        tag.locals.group = group
        tag.expand
      end)
    end

    # Change (Dean, 18 Dec 2026): outside email, r:site is Radiant's own,
    # so r:site:title, r:site:host and r:site:dev_host work on pages. The
    # old tag replaced Radiant's and failed outside email. The reader's
    # site:name, site:url and site:login_url still work only in email.
    tag "site" do |tag|
      vars = mailer_vars(tag)
      next env(tag).radiant_tag("site", tag) unless vars
      raise TagError, "no site" unless (tag.locals.site = vars[:@site])

      tag.expand
    end

    def self.email_site(tag)
      raise TagError, "r:site currently only works in email" unless mailer_vars(tag)

      tag.locals.site
    end

    tag("site:name") { |tag| (s = email_site(tag)).is_a?(Hash) ? s[:name] : s.name }
    tag("site:url") { |tag| (s = email_site(tag)).is_a?(Hash) ? s[:url] : s.base_domain }
    tag("site:login_url") { |tag| email_site(tag) && env(tag).url(:reader_login_url, host: mailer_vars(tag)[:@host]) }

    tag "recipient" do |tag|
      vars = mailer_vars(tag)
      raise TagError, "r:recipient only works in email" unless vars
      raise TagError, "no recipient" unless (tag.locals.recipient = vars[:@reader])

      tag.expand
    end

    RECIPIENT_FIELDS.each do |field|
      tag("recipient:#{field}") { |tag| escape(tag.locals.recipient.public_send(field)) }
    end

    tag("recipient:organisation") { |tag| escape(tag.locals.recipient.post_organisation) }
    tag("recipient:if_organisation") { |tag| tag.expand unless blank?(tag.locals.recipient.post_organisation) }
    tag("recipient:unless_organisation") { |tag| tag.expand if blank?(tag.locals.recipient.post_organisation) }

    # Kept, as decided: a new reader's password is kept until they first
    # log in, so welcome emails can show it.
    tag("recipient:password") { |tag| escape(tag.locals.recipient.clear_password) || "<encrypted>" }

    def self.host(tag) = mailer_vars(tag)[:@host]

    tag("recipient:url") { |tag| env(tag).url(:reader_url, tag.locals.recipient, host: host(tag)) }
    tag("recipient:edit_preferences_url") { |tag| env(tag).url(:reader_account_url, host: host(tag)) }
    tag("recipient:edit_profile_url") { |tag| env(tag).url(:reader_edit_profile_url, host: host(tag)) }
    tag("recipient:if_activated") { |tag| tag.expand if tag.locals.recipient.activated? }
    tag("recipient:unless_activated") { |tag| tag.expand unless tag.locals.recipient.activated? }
    tag("recipient:if_clear_password") { |tag| tag.expand unless blank?(tag.locals.recipient.clear_password) }
    tag("recipient:unless_clear_password") { |tag| tag.expand if blank?(tag.locals.recipient.clear_password) }
    tag "recipient:activation_url" do |tag|
      r = tag.locals.recipient
      env(tag).url(:activate_me_url, r, activation_code: r.perishable_token, host: host(tag))
    end
    tag "recipient:repassword_url" do |tag|
      r = tag.locals.recipient
      env(tag).url(:repassword_me_url, r, confirmation_code: r.perishable_token, host: host(tag))
    end

    tag "sender" do |tag|
      raise TagError, "r:sender only works in email" unless mailer_vars(tag)

      tag.expand
    end
    # Fix: the sender's name and address, which the old tags looked up
    # under the wrong keys.
    tag("sender:name") { |tag| mailer_vars(tag)[:@sender] }
    tag("sender:address") { |tag| mailer_vars(tag)[:@reply_to] }

    # Gives the links and images inside it the site's address, for content
    # shared with the website, such as a newsletter's.
    # Fix: every link within the site. The old pattern missed one without a
    # leading slash that starts with any of the letters in http: or mailto:,
    # such as "members/news".
    SITE_LINK = /\b(href|src)\s*=\s*(["'])\s*(?![a-z][a-z0-9+.-]*:|#)([^"'<>]+?)\s*\2/i

    tag "absolutize_relative_links" do |tag|
      site = "#{env(tag).site_address.delete_suffix('/')}/"
      tag.expand.gsub(SITE_LINK) do
        attribute, quote, link = $1, $2, $3
        full = link.start_with?("//") ? "#{site[/\A[^:]+:/]}#{link}" : "#{site}#{link.delete_prefix('/')}"
        "#{attribute}=#{quote}#{full}#{quote}"
      end
    end

    tag "message" do |tag|
      raise TagError, "no message!" unless tag.locals.message

      tag.expand
    end
    tag("message:subject") { |tag| tag.locals.message.subject }
    tag("message:body") { |tag| tag.locals.message.filtered_body }
    tag("message:url") { |tag| env(tag).url(:preview_message_path, tag.locals.message) }
    tag "message:link" do |tag|
      attributes = tag.attr.dup.inject(+"") { |s, (k, v)| s << %(#{k.downcase}="#{v}" ) }.strip
      attributes = " #{attributes}" unless attributes.empty?
      text = tag.double? ? tag.expand : tag.render("message:subject")
      %(<a href="#{tag.render('message:url')}"#{attributes}>#{text}</a>)
    end
  end
end
