module RadiantReader
  # The old admin helpers (Admin::ReadersHelper, Admin::GroupsHelper,
  # Admin::MessagesHelper and the admin parts of ReaderHelper), for the
  # reader's admin pages.
  module AdminHelper
    # A tag's help, written in Textile, as Radiant's own list shows it.
    def textile_help(help)
      RedCloth.new(::Radiant::Taggable::Util.strip_leading_whitespace(help)).tap { _1.hard_breaks = false }.to_html
    end

    # A line naming a message's groups, each a link to its page. The names
    # are escaped; the rest is the locale file's. (The links showed as
    # their HTML until 2 Jan 2027.)
    def message_groups_line(message, key)
      links = to_sentence(message.groups.map { |group| link_to(group.name, admin_group_url(group)) })
      t("reader_extension.#{key}", links:, count: message.groups.size).html_safe
    end

    # When a message with a function (or none) is sent, for the form. A
    # function another extension adds may have no words for it.
    def when_message_sent(function)
      return t("reader_extension.message_sent_by_hand") unless function
      return t("reader_extension.message_not_sent.#{function}") if function.never_sent?

      occasion = t("reader_extension.message_function.#{function}", default: "")
      [(t("reader_extension.message_sent_when", occasion:) if occasion.present?),
       (t("reader_extension.message_needs_group") if function.needs_group?),
       (t("reader_extension.message_every_group_or_one") if function.for_every_group?)].compact.join(" ")
    end

    # Whether the reader settings' form shows this section: the one whose
    # Edit was pressed, or every section without one. Other extensions'
    # sections ask it too, and give their Edit button the same name.
    def settings_section?(name) = params[:section].blank? || params[:section].to_s == name.to_s

    def render_reader_group_node(group, locals = {})
      render_node("radiant_reader/admin/readers/reader_group_node", group, locals)
    end

    # The group form's menus, from the old ReaderHelper: a group's possible
    # parents (any group but itself, indented by depth), and pages for its
    # home page (every page but those whose title starts with _, and those
    # below them).
    def parent_group_options_for_select(group = nil)
      options_from_tree(Group.arrange, except: group).unshift([t("reader_extension.none_option"), nil])
    end

    def options_from_tree(tree, options = {})
      depth = options[:depth] || 0
      tree.each_pair.with_object([]) do |(group, children), list|
        next if group == options[:except]

        list << [(". " * depth) + group.name, group.id]
        list.concat options_from_tree(children, depth: depth + 1, except: options[:except]) if children.any?
      end
    end

    def choose_page(object, field, select_options = {})
      root = ::Page.respond_to?(:homepage) ? ::Page.homepage : ::Page.find_by(parent_id: nil)
      options = page_option_branch(root)
      options.unshift [t("reader_extension.none_option"), nil]
      select object, field, options, select_options
    end

    def page_option_branch(page, depth = 0)
      return [] if page.title.first == "_"

      [["#{'. ' * depth}#{h(page.title)}", page.id]] + page.children.flat_map { page_option_branch(_1, depth + 1) }
    end

    def render_admin_group_node(group, locals = {})
      render_node("radiant_reader/admin/groups/group_node", group, locals)
    end

    def render_message_group_node(group, locals = {})
      render_node("radiant_reader/admin/messages/message_group_node", group, locals)
    end

    # Radiant's button names a new record after its class, which would be
    # "Radiant Reader/Reader"; this names it as before ("Create reader").
    def save_model_button(model, options = {})
      if model.new_record?
        name = model.model_name.element
        options[:label] ||= t("buttons.create", name: t(name, default: name.humanize.titlecase),
                                                default: "Create #{name.humanize.titlecase}")
      end
      super
    end

    def pretty_groups(groups)
      groups.map { |group| group_tag(group) }.join("\n").html_safe
    end

    def pretty_group_links(groups)
      groups.map { |group| link_to(group_tag(group), admin_group_path(group), class: "group_link") }.join("\n").html_safe
    end

    def group_tag(group)
      content_tag(:span, group.name, class: "group_tag #{group.name.parameterize}")
    end

    # Each group's tag in a colour of its own, worked out from its id as
    # before, but paler, with dark text and an edge (admin/reader.css has
    # its shape), and stronger on hover (Dean, 26 December 2026).
    def css_for_readers_groups(readers)
      groups = readers.map(&:groups).flatten.uniq.compact
      groups.map do |group|
        group_name = group.name.parameterize
        hue = ((Math.sin(group.id * 431.26570001) + 1) / 2) * 20_000 % 360
        ".group_tag.#{group_name} { background-color: #{hsl_html(hue, 55, 93)}; border-color: #{hsl_html(hue, 35, 74)}; color: #{hsl_html(hue, 45, 24)}; } \n" \
          "a:hover .group_tag.#{group_name} { background-color: #{hsl_html(hue, 55, 85)}; }"
      end.join("\n")
    end

    def scrub_html(text)
      Sanitize.fragment(textilize(text))
    end

    def truncate_words(text = "", options = {})
      return "" if text.blank?

      options = { length: options } unless options.is_a? Hash
      options.reverse_merge!(length: 30, omission: "&hellip;")
      words = text.split
      length = options[:length].to_i
      options[:omission] = "" unless words.size > length
      words[0..(length - 1)].join(" ") + options[:omission]
    end

    private

    def render_node(partial, group, locals)
      @current_node = group
      locals.reverse_merge!(level: 0, simple: false).merge!(group: group)
      render partial: partial, locals: locals
    end

    # An HSL colour (hue in degrees, saturation and lightness in percent)
    # as #rrggbb.
    def hsl_html(hue, saturation, lightness)
      h = hue / 360.0
      s = saturation / 100.0
      l = lightness / 100.0
      q = l < 0.5 ? l * (1 + s) : l + s - (l * s)
      p = (2 * l) - q
      rgb = [h + (1 / 3.0), h, h - (1 / 3.0)].map do |t|
        t += 1 if t.negative?
        t -= 1 if t > 1
        v = if t < 1 / 6.0 then p + ((q - p) * 6 * t)
            elsif t < 1 / 2.0 then q
            elsif t < 2 / 3.0 then p + ((q - p) * ((2 / 3.0) - t) * 6)
            else p
            end
        (v * 255).round
      end
      format("#%02x%02x%02x", *rgb)
    end
  end
end
