module RadiantReader
  # From the old app/helpers/reader_helper.rb: the parts the reader's own
  # pages use. The admin pages' parts come with them. Its Gravatar helpers
  # aren't ported: readers upload their own photos instead, with their
  # initials when they haven't (Dean, 19 Dec 2026).
  module ReaderHelper
    # A reader's photo at a size in pixels, square, from the smallest
    # thumbnail at least that big; or, without one, their initials: the
    # first letter of their forename and surname, or of their preferred
    # name if they have neither.
    def reader_photo(reader, size: 40, **options)
      return "".html_safe unless reader

      if reader.photo?
        classes = ["photo", options.delete(:class)].compact.join(" ")
        variant = reader.photo.variant(PhotoUpload.variant_for(size))
        return image_tag(main_app.rails_representation_path(variant, only_path: true),
                         alt: reader.preferred_name, title: reader.preferred_name, width: size, height: size,
                         class: classes, **options)
      end

      letters = [reader.forename, reader.surname].filter_map { _1.to_s.strip[0] }.join
      letters = reader.preferred_name.to_s.strip[0].to_s if letters.empty?
      classes = ["photo", "initials", options.delete(:class)].compact.join(" ")
      content_tag(:span, letters.upcase, class: classes, title: reader.preferred_name,
                                         style: "width:#{size}px;height:#{size}px;line-height:#{size}px", **options)
    end

    # Locale text that holds HTML, shown as written, as the old Haml views
    # did, with the values put into it escaped: they may be what a reader
    # typed, such as their name.
    def t_html(key, **values)
      t(key, **values.transform_values { _1.is_a?(String) ? ERB::Util.html_escape(_1) : _1 }).html_safe
    end

    def link_to_reader(reader)
      if (page = (::ReaderPage.first if defined?(::ReaderPage)))
        page.url_for(reader)
      else
        reader_url(reader)
      end
    end

    def link_to_group(group)
      if (page = group.homepage)
        link_to group.name, page.url
      else
        link_to group.name, group_url(group)
      end
    end

    def link_to_message(message)
      link_to message.subject, message_url(message)
    end

    # A reader's description: Textile, then only the tags the old GENEROUS
    # sanitize setting allowed. Readers write it, so nothing else gets
    # through.
    def clean_html(text)
      Sanitize.fragment(textilize(text), Sanitize::Config.merge(RadiantReader::GENEROUS)).html_safe
    end

    # Rails 2's textilize, which Rails 8 doesn't have. Its default options
    # were never used, so it's plain RedCloth.
    def textilize(text)
      text.blank? ? "" : RedCloth.new(text.to_s, []).to_html
    end

    def pagination_and_summary_for(list, name = "")
      %(<div class="pagination">
        #{will_paginate list, container: false}
        <span class="pagination_summary">
          #{pagination_summary(list, name)}
        </span>
      </div>
    ).html_safe
    end

    def pagination_summary(list, name = "")
      total = list.total_entries
      start = list.offset + 1
      finish = [list.offset + list.per_page, list.total_entries].min
      t("reader_extension.showing_of_total", count: total, start:, finish:, name:, names: name.pluralize)
    end

    def friendly_date(datetime)
      I18n.l(datetime, format: friendly_date_format(datetime)) if datetime
    end

    def friendly_date_format(datetime)
      return unless datetime && (date = datetime.to_date)

      if date == Date.today then :today
      elsif date == Date.yesterday then :yesterday
      elsif date > 6.days.ago.to_date then :recently
      elsif date.year == Date.today.year then :this_year
      else :standard
      end
    end

    # The countries, with a blank first. The reader's own is chosen, even
    # one that isn't in the list, so saving the form never changes it. A
    # reader without any address starts with the reader.default_country
    # setting's (Dean, 26 Dec 2026); it was always "USA".
    def country_options_for_select(reader)
      countries = RadiantReader::PostalAddress::COUNTRIES
      country = reader.post_country.presence
      country ||= Radiant::Config["reader.default_country"].presence unless reader.persisted? && reader.postal_address?
      options_for_select(["", *([country] - countries).compact, *countries], country)
    end

    # Whether there's a directory for others to find a reader in.
    # The words above the registration form (reader.registration_words), or
    # nil. Administrators write them, as HTML or as plain paragraphs.
    def registration_words
      words = Radiant::Config["reader.registration_words"].to_s.strip
      return if words.empty?

      words.match?(%r{</?[a-z]}i) ? words.html_safe : simple_format(words)
    end

    def directory? = %w[public private grouped].include?(Radiant::Config["reader.directory_visibility"])

    def email_link(address)
      rails2_mail_to(address, nil, encode: :hex, replace_at: " at ", class: "mailto")
    end

    # Rails 2.3's mail_to with encode: :hex, which Rails 8 dropped: the
    # address is shown as character entities, with " at " for @, and linked
    # with each letter and digit %-encoded, so harvesters reading the page
    # source find no address. Ported from actionpack 2.3.18 (MIT licensed).
    RAILS2_ESCAPES = { "&" => "&amp;", ">" => "&gt;", "<" => "&lt;", '"' => "&quot;" }.freeze

    def rails2_mail_to(email_address, name = nil, encode: nil, replace_at: nil, **html_options)
      email_address = email_address.to_s
      obfuscated = email_address.gsub(/[&"><]/, RAILS2_ESCAPES) # Rails 2.3's html_escape left ' alone
      obfuscated = obfuscated.gsub("@", replace_at) if replace_at
      return mail_to(email_address, name || obfuscated.html_safe, html_options) unless encode.to_s == "hex"

      text = name ? ERB::Util.html_escape(name) : obfuscated.each_byte.map { format("&#%d;", _1) }.join
      href = "mailto:".each_byte.map { format("&#%d;", _1) }.join +
             email_address.each_byte.map { |c| c.chr =~ /\w/ ? format("%%%x", c) : c.chr }.join
      attributes = html_options.map { |key, value| %( #{key}="#{ERB::Util.html_escape(value)}") }.join
      %(<a#{attributes} href="#{href.gsub('"', "&quot;")}">#{text}</a>).html_safe
    end

    def render_group_node(group, locals = {})
      @current_node = group
      locals = locals.reverse_merge(level: 0, simple: false).merge(group:)
      render partial: "radiant_reader/groups/group_node", locals:
    end
    # The record's errors as a list, leaving out some fields, with each
    # field's last error as before. Messages come from the locale file and
    # may hold a link, so they're shown as written.
    def error_messages_except(record, excluded_fields)
      errors = errors_except(record, excluded_fields)
      return if errors.empty?

      nodes = errors.map do |key, value|
        content_tag(:li, content_tag(:strong, key.to_s.humanize.titleize) + ": #{value}".html_safe)
      end
      content_tag(:ul, safe_join(nodes, "\n"), class: "error_list")
    end

    private

    def errors_except(record, excluded_fields)
      record.errors.each_with_object({}) do |error, results|
        results[error.attribute] = error.message unless excluded_fields.include?(error.attribute.to_sym)
      end
    end
  end
end
