module RadiantReader
  # The help for the reader's Radius tags, shown under Available Tags in
  # Radiant's page editor, by tag name. In Textile, as Radiant's own is.
  # It's from the old modules' descriptions, checked against what each
  # tag does; the tags they left out are described too.
  module TagHelp
    ALL = {}

    def self.help(name, text, usage)
      ALL[name] = "#{text.strip}\n\n*Usage:*\n\n<pre><code>#{usage.strip}</code></pre>\n"
    end

    # What each reader field holds.
    FIELDS = {
      name: "name", forename: "forename", surname: "surname", nickname: "nickname",
      preferred_name: "nickname or, without one, their full name",
      preferred_informal_name: "nickname or, without one, their forename",
      email: "email address", description: "description of themself", login: "login name",
      honorific: "honorific, such as Dr", post_line1: "postal address's first line",
      post_line2: "postal address's second line", post_city: "postal address's town or city",
      post_province: "postal address's province or region", postcode: "postcode",
      post_country: "postal address's country", phone: "phone number", mobile: "mobile number"
    }.freeze

    # Pages

    help "reader_css", <<~TEXT, "<r:reader_css />"
      Renders a link to the reader extension's stylesheet, for the head of a layout. It
      styles the account forms and pages, and hides the forms' spam trap.
    TEXT
    help "reader_js", <<~TEXT, "<r:reader_js />"
      Renders a script tag for the reader extension's JavaScript, for a layout. It lets
      visitors close notices and open and close parts of the account pages.
    TEXT

    help "readers", <<~TEXT, <<~USAGE
      Gives access to the site's readers. It renders nothing itself; see
      @<r:readers:each>@.
    TEXT
      <r:readers><r:each>...</r:each></r:readers>
    USAGE
    help "readers:each", <<~TEXT, <<~USAGE
      Cycles through the readers. Inside this tag, @<r:reader>@ tags refer to each reader
      in turn.

      *Take care:* every reader is listed, or every reader in the group given, whoever is
      looking. Use it only on a page restricted to those who may see them.

      * @group@ lists only the readers in the group with this name or id
      * @by@ is the field to sort by, @name@ by default, and @order="desc"@ reverses it
      * @limit@ lists only so many readers, and @offset@ skips that many first
      * @paginated="true"@ lists them a page at a time, with links to the other pages. @per_page@ and the other attributes of @<r:pagination />@ work as on @<r:children:each>@
    TEXT
      <r:readers:each [group="Members"] [by="name|surname|created_at|..."] [order="asc|desc"]
        [limit="number"] [offset="number"] [paginated="true"] [per_page="number"]>
        <r:reader:name />
      </r:readers:each>
    USAGE
    help "reader_list", <<~TEXT, <<~USAGE
      Renders the list for @<r:readers:each>@, and isn't usually called directly. It gives
      an error where there is no list of readers.
    TEXT
      <r:readers:each>...</r:readers:each>
    USAGE

    help "reader", <<~TEXT, <<~USAGE
      Gives access to one reader's details. It renders nothing itself; use it around the
      tags below, or join their names to it, as in @<r:reader:name />@.

      Inside @<r:readers:each>@ it is the reader being listed. With an @id@ it is the
      reader with that id. Otherwise it is the reader signed in, and it renders nothing if
      nobody is.

      The reader signed in is known only on account pages and on pages restricted to a
      group. Other pages are cached and shown to everyone alike, so nobody counts as
      signed in on them.
    TEXT
      <r:reader>Hello <r:preferred_informal_name /></r:reader>
      <r:reader id="12"><r:name /></r:reader>
    USAGE
    FIELDS.each { |field, words| help "reader:#{field}", <<~TEXT, "<r:reader:#{field} />" }
      Renders the reader's #{words}. See @<r:reader>@ for which reader that is.
    TEXT
    help "reader:organisation", <<~TEXT, "<r:reader:organisation />"
      Renders the organisation in the reader's postal address.
    TEXT
    help "reader:if_organisation", <<~TEXT, "<r:reader:if_organisation>...</r:reader:if_organisation>"
      Renders the contained elements only if the reader has given an organisation.
    TEXT
    help "reader:unless_organisation", <<~TEXT, "<r:reader:unless_organisation>...</r:reader:unless_organisation>"
      Renders the contained elements only if the reader hasn't given an organisation.
    TEXT
    help "reader:postal_address", <<~TEXT, %(<r:reader:postal_address [newline="<br />"] />)
      Renders the reader's postal address: its lines, city, postcode, province and country.
      The @newline@ attribute is what goes between them. By default it is an ordinary new
      line, which browsers show as a space, so give @<br />@ on a page.
    TEXT
    help "reader:controls", <<~TEXT, "<r:reader:controls />"
      Renders the same greeting and links as @<r:reader_welcome />@, but only if a reader is
      signed in. To invite others to log in, use @<r:reader_welcome />@.
    TEXT
    help "reader_welcome", <<~TEXT, "<r:reader_welcome />"
      Greets the reader signed in, with links to log out and to their dashboard, the
      directory, their account and their profile. A reader who hasn't activated their
      account is asked to.

      If nobody is signed in, it asks the visitor to log in or, if the
      @reader.allow_registration?@ setting is on, to log in or register. To show nothing
      instead, use @<r:reader:controls />@.

      On a cached page, which is any that isn't restricted to a group, it renders an empty
      @<div class="remote_controls">@ for a script of your own to fill.
    TEXT

    help "if_reader", <<~TEXT, "<r:if_reader>Hello <r:reader:name /></r:if_reader>"
      Renders the contained elements only if a reader is signed in. On a cached page, which
      is any that isn't restricted to a group, nobody counts as signed in. With an @id@
      attribute, it is whether there is a reader with that id.
    TEXT
    help "unless_reader", <<~TEXT, "<r:unless_reader>Please log in</r:unless_reader>"
      Renders the contained elements if no reader is signed in, and always on a cached page,
      which is any that isn't restricted to a group.
    TEXT

    help "reader_access", <<~TEXT, <<~USAGE
      Renders the names of the groups the current page is restricted to, joined by commas:
      its own groups and those of the pages above it. If anyone may see the page, it renders
      "unrestricted", or the @unrestricted_string@ attribute.

      To lay the groups out yourself, use it as a double tag with
      @<r:groups:each>@ inside.
    TEXT
      <r:reader_access [unrestricted_string="everyone"] />

      <r:reader_access [unrestricted_string="everyone"]>
        <r:groups:each><a href="<r:group:url />"><r:group:name /></a> </r:groups:each>
      </r:reader_access>
    USAGE
    help "reader_access:groups", <<~TEXT, "<r:reader_access><r:groups><r:each>...</r:each></r:groups></r:reader_access>"
      Gives access to the groups the current page is restricted to. It renders nothing
      itself; see @<r:reader_access:groups:each>@.
    TEXT
    help "reader_access:groups:each", <<~TEXT, <<~USAGE
      Cycles through the groups the current page is restricted to, its own and those of the
      pages above it, each once. Inside this tag, @<r:group>@ tags refer to each group in
      turn.
    TEXT
      <r:reader_access>
        <r:groups:each><r:group:name /> </r:groups:each>
      </r:reader_access>
    USAGE

    help "truncated", <<~TEXT, <<~USAGE
      Shortens the contained text to so many @words@, 30 by default, or so many characters
      with @chars@. If anything is cut off, it ends with the @omission@ attribute, an
      ellipsis (&hellip;) by default, which counts towards @chars@.

      HTML tags are removed first, unless @allow_html="true"@ is given. You probably don't
      want that: tags may be left open, and they count towards the length.
    TEXT
      <r:truncated words="30"><r:content part="body" /></r:truncated>
      <r:truncated chars="100" omission=" (continued)"><r:content /></r:truncated>
      <r:truncated words="100" allow_html="true"><r:content /></r:truncated>
    USAGE

    # Groups

    help "group", <<~TEXT, <<~USAGE
      Gives access to one group's details. It renders nothing itself; use it around the tags
      below, or join their names to it, as in @<r:group:name />@.

      Without an @id@ or @name@, it is the group being listed, inside a tag such as
      @<r:group:subgroups:each>@; in an email, the group the message is for; and otherwise
      the group whose home page this is. It renders nothing if there is no group.

      To choose a group, put its @id@ or @name@ on this tag, around the others. Anyone who
      can see the page sees what these tags show, whether or not they are in the group.
    TEXT
      <r:group:name />
      <r:group id="1"><r:name /> <r:url /></r:group>
      <r:group name="Members"><r:description /></r:group>
    USAGE
    help "group:name", "Renders the group's name. Works in emails too.", "<r:group:name />"
    help "group:description", "Renders the group's description. Works in emails too.", "<r:group:description />"
    help "group:url", <<~TEXT, %(<a href="<r:group:url />"><r:group:name /></a>)
      Renders the path of the group's home page, such as @/members/@, or nothing if it has
      none.
    TEXT
    help "group:homepage", <<~TEXT, "<r:group:homepage><r:link /></r:group:homepage>"
      Page tags inside this tag refer to the group's home page. Renders nothing if the group
      has none.
    TEXT
    help "group:if_messages", <<~TEXT, "<r:group:if_messages>...</r:group:if_messages>"
      Renders the contained elements only if the group has any messages that
      @<r:group:messages:each>@ would list.
    TEXT
    help "group:unless_messages", <<~TEXT, "<r:group:unless_messages>...</r:group:unless_messages>"
      Renders the contained elements only if the group has no messages that
      @<r:group:messages:each>@ would list.
    TEXT
    help "group:messages", <<~TEXT, "<r:group:messages><r:each>...</r:each></r:group:messages>"
      Gives access to the group's messages. It renders nothing itself; see
      @<r:group:messages:each>@.
    TEXT
    help "group:messages:each", <<~TEXT, <<~USAGE
      Cycles through the messages that belong to the group and have been sent, though not
      necessarily to the reader who is looking. Messages with a purpose of their own, such
      as welcomes and password resets, are left out. Inside this tag, @<r:message>@ tags
      refer to each message in turn.
    TEXT
      <r:group:messages:each>
        <r:message:link />
      </r:group:messages:each>
    USAGE
    help "group:subgroups", <<~TEXT, "<r:group:subgroups><r:each>...</r:each></r:group:subgroups>"
      Gives access to the groups directly below this one. It renders nothing itself; see
      @<r:group:subgroups:each>@.
    TEXT
    help "group:subgroups:each", <<~TEXT, <<~USAGE
      Cycles through the groups directly below this one. Inside this tag, @<r:group>@ tags
      refer to each of them in turn. They come in the order set in the admin, unless @by@
      gives another field to sort by. @order="desc"@ reverses the order.
    TEXT
      <r:group:subgroups:each [by="position|name|created_at|..."] [order="asc|desc"]>
        <r:group:name />
      </r:group:subgroups:each>
    USAGE

    # Messages, on pages

    help "message", <<~TEXT, "<r:message><r:subject /></r:message>"
      Gives access to one message's details, inside @<r:group:messages:each>@. It renders
      nothing itself; use it around the tags below, or join their names to it, as in
      @<r:message:subject />@. Anywhere else it gives an error.
    TEXT
    help "message:subject", "Renders the message's subject.", "<r:message:subject />"
    help "message:body", "Renders the message itself, as formatted by its filter.", "<r:message:body />"
    help "message:url", <<~TEXT, %(<a href="<r:message:url />">Read it</a>)
      Renders the path of the page that shows the message.
    TEXT
    help "message:link", <<~TEXT, <<~USAGE
      Renders a link to the page that shows the message. The link's text is the message's
      subject or, in a double tag, what is inside it. Any attributes, such as @class@, are
      passed on to the HTML @a@ tag.
    TEXT
      <r:message:link [class="name"] />
      <r:message:link>Read it</r:message:link>
    USAGE

    # Emails

    help "site", <<~TEXT, "<r:site><r:name /></r:site>"
      Gives access to the site's own details. It renders nothing itself; use it around the
      tags below, or join their names to it, as in @<r:site:name />@.
    TEXT
    { "name" => "the site's name", "url" => "the site's address",
      "login_url" => "the full address of the page where readers log in" }.each do |name, words|
      help "site:#{name}", "Only for use in emails, and an error elsewhere. Renders #{words}.", "<r:site:#{name} />"
    end

    help "recipient", <<~TEXT, "<r:recipient><r:name /></r:recipient>"
      Only for use in emails, and an error elsewhere. Gives access to the details of the
      reader being emailed. It renders nothing itself; use it around the tags below, or join
      their names to it, as in @<r:recipient:name />@.
    TEXT
    %i[name forename surname nickname preferred_name preferred_informal_name email description honorific].each do |field|
      help "recipient:#{field}", <<~TEXT, "<r:recipient:#{field} />"
        Only for use in emails. Renders the #{FIELDS[field]} of the reader being emailed.
      TEXT
    end
    { preferred_name: "full name", preferred_informal_name: "forename" }.each do |field, other|
      help "recipient:#{field}", <<~TEXT, "<r:recipient:#{field} />"
        Only for use in emails. Renders the nickname of the reader being emailed or, without
        one, their #{other}.
      TEXT
    end
    help "recipient:description", <<~TEXT, "<r:recipient:description />"
      Only for use in emails. Renders how the reader being emailed describes themself.
    TEXT
    help "recipient:organisation", <<~TEXT, "<r:recipient:organisation />"
      Only for use in emails. Renders the organisation in the postal address of the reader
      being emailed.
    TEXT
    { "if_organisation" => "has given an organisation", "unless_organisation" => "hasn't given an organisation",
      "if_activated" => "has activated their account", "unless_activated" => "hasn't activated their account",
      "if_clear_password" => "has a password that @<r:recipient:password />@ can show",
      "unless_clear_password" => "has no password that @<r:recipient:password />@ can show" }.each do |name, words|
      help "recipient:#{name}", <<~TEXT, "<r:recipient:#{name}>...</r:recipient:#{name}>"
        Only for use in emails. Renders the contained elements only if the reader being
        emailed #{words}.
      TEXT
    end
    help "recipient:password", <<~TEXT, <<~USAGE
      Only for use in emails. Renders the password of the reader being emailed, if it is
      still known, or @<encrypted>@.

      A password is forgotten once the reader has logged in, so in normal use it is known
      only for welcome and activation messages. Emails can be read by others, so a link made
      with @<r:recipient:repassword_url />@ or @<r:recipient:activation_url />@ is safer.
    TEXT
      <r:recipient:if_clear_password>
        Your password is <r:recipient:password />
      </r:recipient:if_clear_password>
    USAGE
    { "url" => "the page about the reader being emailed", "edit_preferences_url" => "the page where readers change their account settings",
      "edit_profile_url" => "the page where readers change their profile",
      "activation_url" => "the page that activates the account of the reader being emailed. It works for that reader only",
      "repassword_url" => "the page where the reader being emailed can set a new password. It works for that reader only" }.each do |name, words|
      help "recipient:#{name}", <<~TEXT, %(<a href="<r:recipient:#{name} />">...</a>)
        Only for use in emails. Renders the full address of #{words}.
      TEXT
    end

    help "sender", <<~TEXT, "<r:sender><r:name /></r:sender>"
      Only for use in emails, and an error elsewhere. Gives access to the sender's details.
      It renders nothing itself; use it around the tags below, or join their names to it, as
      in @<r:sender:name />@.
    TEXT
    help "sender:name", <<~TEXT, "<r:sender:name />"
      Only for use in emails. Renders the name the email is from.
    TEXT
    help "sender:address", <<~TEXT, "<r:sender:address />"
      Only for use in emails. Renders the address that replies to the email go to.
    TEXT

    help "absolutize_relative_links", <<~TEXT, <<~USAGE
      Gives the links and images inside it the site's address, from the @site.host@ setting.
      Useful in emails for content shared with the website, whose links would lead nowhere
      in an email program. Links that are complete already, such as those to other sites and
      email addresses, stay as they are.
    TEXT
      <r:absolutize_relative_links>
        <r:find path="/news"><r:content /></r:find>
      </r:absolutize_relative_links>
    USAGE

    ALL.freeze
  end
end
