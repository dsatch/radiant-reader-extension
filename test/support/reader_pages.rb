require "haml"
require "haml/rails_template"

module RadiantReader
  # What the reader's page tests share: a Radiant layout showing each part,
  # the settings and readers they start from, and the copies of the old
  # Haml views each page is compared with.
  module ReaderPages
    extend ActiveSupport::Concern

    LAYOUT = <<~RADIUS.freeze
      <div id="page"><h1><r:title /></h1><nav><r:breadcrumbs /></nav>
      <% %w[controls signals welcome person section_navigation introduction body sidebar].each do |part| %>
      <div id="<%= part %>"><r:content part="<%= part %>" /></div>
      <% end %>
      </div>
    RADIUS

    included do
      setup do
        @show_exceptions = Rails.application.env_config["action_dispatch.show_exceptions"]
        Rails.application.env_config["action_dispatch.show_exceptions"] = :none # errors raise in the tests
        Layout.create!(name: "Reader", content: ERB.new(LAYOUT).result)
        { "reader.layout" => "Reader", "email.name" => "Tree Growers", "email.address" => "office@example.nz", "email.prefix" => nil,
          "email.layout" => nil, "site.name" => "Tree Growers", "site.host" => "trees.example.com" }.each do |key, value|
          Radiant::Config[key] = value
        end
        %w[activation password_reset welcome].each do |function|
          Message.create!(subject: function.humanize, body: "<r:recipient:name />", function_id: function)
        end
        @ann = Reader.create!(name: "Ann Smith", nickname: "annie", email: "ann@example.nz", password: "Pinewood7",
                              password_confirmation: "Pinewood7", activated_at: 1.year.ago)
        @bo = Reader.create!(name: "Bo Li", email: "bo@example.nz", password: "Kauri88", password_confirmation: "Kauri88")
        ActionMailer::Base.deliveries.clear
      end

      teardown { Rails.application.env_config["action_dispatch.show_exceptions"] = @show_exceptions }
    end

    def sign_in(email = "annie", password = "Pinewood7")
      post "/account/reader_session", params: { reader_session: { email:, password: } }
    end

    def signed_in_reader = Reader.current

    # Each page, rendered with the new views and with the old ones.

    OLD_VIEWS = %w[reader_sessions/new.html.haml reader_sessions/_login_form.html.haml
                   reader_activations/show.html.haml reader_activations/_activation_required.haml
                   password_resets/new.html.haml password_resets/create.html.haml password_resets/edit.html.haml
                   accounts/_controls.html.haml accounts/_flasher.html.haml
                   accounts/permission_denied.html.haml
                   readers/_description.html.haml readers/_directory.html.haml readers/_links.html.haml
                   readers/_list.html.haml readers/_memberships.html.haml readers/_profile.html.haml
                   readers/_reader.html.haml readers/index.html.haml readers/show.html.haml
                   groups/_group.html.haml groups/_group_node.html.haml groups/index.html.haml groups/show.html.haml
                   memberships/_membership.html.haml messages/preview.html.haml messages/show.html.haml
                   shared/_standard_reader_parts.html.haml shared/not_allowed.html.haml
                   admin/readers/_form.html.haml admin/readers/_password_fields.html.haml
                   admin/readers/_reader_group_node.html.haml admin/readers/_reader_groups.html.haml
                   admin/readers/edit.html.haml admin/readers/index.html.haml admin/readers/new.html.haml
                   admin/groups/_form.html.haml admin/groups/_group_node.html.haml admin/groups/_list_head.html.haml
                   admin/groups/edit.html.haml admin/groups/index.html.haml admin/groups/new.html.haml
                   admin/groups/reorder.html.haml admin/groups/show.html.haml
                   admin/memberships/_reader.html.haml admin/memberships/_role.html.haml
                   admin/memberships/_role_form.html.haml admin/permissions/_page.html.haml
                   admin/messages/_form.html.haml admin/messages/_help.html.haml
                   admin/messages/_message_group_node.html.haml admin/messages/edit.html.haml
                   admin/messages/index.html.haml admin/messages/new.html.haml admin/messages/show.html.haml
                   admin/group_invitations/new.html.haml admin/group_invitations/preview.html.haml
                   admin/reader_configuration/edit.html.haml admin/reader_configuration/show.html.haml
                   admin/pages/_groups_column.html.haml admin/pages/_groups_column_header.html.haml].freeze

    # The admin controllers, whose pages are compared too.
    def self.admin_controllers = [RadiantReader::Admin::ReadersController, RadiantReader::Admin::GroupsController,
                                  RadiantReader::Admin::MembershipsController, RadiantReader::Admin::PermissionsController,
                                  RadiantReader::Admin::MessagesController, RadiantReader::Admin::GroupInvitationsController,
                                  RadiantReader::Admin::ReaderConfigurationController, ::Admin::PagesController]

    # The password fields shown and hidden by Radiant's Stimulus controller
    # rather than Prototype, as Radiant's own user form is now.
    STIMULUS_PASSWORD_FIELDS = <<~'HAML'
      %div{"data-controller" => "password-toggle"}
        %p#display_password{"data-password-toggle-target" => "display", :style=> (@reader.new_record? or !@reader.valid?) ? "display: none" : nil}
          %label= t('reader_extension.password')
          %span.value
            &bull;&bull;&bull;&bull;&bull;
            %a.action{:href=>"#", "data-action" => "password-toggle#showChange"}= t('reader_extension.change')
        .set#change_password{"data-password-toggle-target" => "change", :style=> (!@reader.new_record? && @reader.valid?) ? "display: none" : nil}
          %p
            = f.label :password, t('reader_extension.new_password')
            = f.password_field "password", :class => "textbox big", :value => "", :size => 15, :maxlength => 40
          %p
            = f.label :password_confirmation, t('reader_extension.password_confirmation')
            = f.password_field "password_confirmation", :class => "textbox big", :value => "", :size => 15, :maxlength => 40
            - unless @reader.new_record?
              %span
                = t('reader_extension.or')
                %a{:href=>"#", "data-action" => "password-toggle#showDisplay"}= t('reader_extension.cancel')
    HAML

    # The readers list's header row was in two thead elements, one inside
    # the other; browsers show one, which is what the new view has.
    DOUBLE_THEAD = lambda do |source|
      lines = source.lines
      start = lines.index("    %thead\n") or raise "no double thead"
      raise "no double thead" unless lines[start + 1] == "      %thead\n"

      lines.delete_at(start + 1)
      i = start + 1
      while i < lines.size && (lines[i].start_with?("       ") || lines[i].strip.empty?)
        lines[i] = lines[i].sub(/^  /, "") unless lines[i].strip.empty?
        i += 1
      end
      lines.join
    end

    PHOTO = "= content_tag(:div, link_to(reader_photo(@reader, size: (Radiant::Config['reader.gravatar_size'] || 40).to_i, " \
            "class: 'offset'), reader_url(@reader)), class: 'speaker')"

    NEW_SETTINGS = lambda do |source|
      source.sub(/^ *%p.*\n.*show_dobs.*\n/) do |lines|
        %w[show_dobs? show_nicknames? default_country].map { |name| lines.gsub("show_dobs?", name) }.join
      end.sub(/^( *)%p.*\n.*(show|edit)_config.*reader\.layout.*\n/) do |lines|
        lines + (Regexp.last_match(2) == "show" ? WORDS_SHOWN : WORDS_EDITED).gsub(/^(?=.)/, Regexp.last_match(1))
      end
    end

    # The registration page's words (Dean, 26 Dec 2026).
    WORDS_SHOWN = <<~HAML
      %p.ruled
        %label= t("config.reader.registration_words").titlecase
        %span= Radiant::Config["reader.registration_words"]
      %p.ruled= show_config 'reader.registration_seconds'
      %p.ruled= show_config 'reader.registrations_per_hour'
      %p.ruled= show_config 'reader.sign_in_codes?'
      %p.ruled= show_config 'reader.unpublish_private_pages?'
    HAML
    WORDS_EDITED = <<~HAML
      %p
        = label_tag "reader_registration_words", t("config.reader.registration_words")
        = text_area_tag "config[reader.registration_words]", Radiant::Config["reader.registration_words"], :id => "reader_registration_words", :class => "textarea", :rows => 10
        %span.formnote= t("reader_extension.registration_words_about")
      - %w[registration_seconds registrations_per_hour].each do |name|
        %p
          = edit_config "reader.\#{name}"
          %span.formnote= t("reader_extension.\#{name}_about")
    HAML

    # The old views, changed only where Rails 8 needs it: blocks that make
    # forms are output (=) rather than run (-), errors are read the Rails 8
    # way, names are given in full for the engine, and Rails 2's hex
    # mail_to is the ported one (tested against actionpack 2.3.18's own).
    # Haml doesn't escape, as Haml 3 didn't. The decided changes are made to
    # the copies too, and tested on their own: initials where the Gravatar
    # was, no vCard links, the signed-out greeting from the locale, and the
    # directory's @groups.any? fix. Registration, the account page and its
    # forms were rebuilt (Dean, 26 Dec 2026), so have tests of their own.
    def self.old_views
      @old_views ||= begin
        dir = Dir.mktmpdir("old_reader_views")
        Minitest.after_run { FileUtils.remove_entry(dir) }
        legacy = File.expand_path("../../legacy/app/views", __dir__)
        OLD_VIEWS.each do |view|
          source = File.read(File.join(legacy, view))
                       .gsub("- form_for", "= form_for").gsub("- form_tag", "= form_tag")
                       .gsub(/\.errors\.on\((:\w+)\)/, '.errors[\1].first')
                       .gsub("ReaderSession.new", "RadiantReader::ReaderSession.new(controller)")
                       .gsub(%r{(:partial => |partial: )'(shared|accounts|readers|groups|memberships|dashboard|reader_sessions)/},
                             "\\1'radiant_reader/\\2/")
                       .gsub("Group.subscribable", "RadiantReader::Group.subscribable")
                       .gsub(/(?<![:\w])Group\.arrange/, "RadiantReader::Group.arrange")
                       .gsub("t('activerecord.attributes.reader.", "t('activerecord.attributes.radiant_reader/reader.")
                       .gsub("admin_pages_url", "main_app.admin_pages_url")
                       .gsub(%r{'admin/(groups|memberships|permissions)/}, "'radiant_reader/admin/\\1/")
                       .gsub(/^ *- include_javascript.*\n/, "").gsub(/^- @javascripts << .*\n/, "")
                       .gsub("Message.functional", "RadiantReader::Message.functional")
                       .gsub("- Reader.all.each", "- RadiantReader::Reader.all.each")
                       .sub(/^- content_for :person do\n  - if @reader && !@reader.new_record\?\n    = standard_gravatar_for\(@reader\)/,
                            "- content_for :person do\n  - if @reader && !@reader.new_record?\n    #{PHOTO}")
                       .sub("t('reader_extension.navigation.welcome_please_log_in'",
                            "t(Radiant::Config['reader.allow_registration?'] ? 'reader_extension.welcome_please_log_in' : " \
                            "'reader_extension.welcome_please_log_in_only'")
                       .gsub("@groups.any\n", "@groups.any?\n")
                       .gsub("mail_to reader.email, nil, :encode => 'hex'", "rails2_mail_to reader.email, nil, :encode => 'hex'")
          source = old_view_changes(view, source)
          path = File.join(dir, "radiant_reader", view)
          FileUtils.mkdir_p(File.dirname(path))
          File.write(path, source)
        end
        dir
      end
    end

    # The decided changes, view by view, each checked to apply.
    def self.old_view_changes(view, source)
      changes = {
        # The greeting goes to the account page, and the directory's links
        # show only where there's a directory (Dean, 26 Dec 2026).
        "accounts/_controls.html.haml" => [["current_reader.preferred_name), reader_profile_url", "current_reader.preferred_name), reader_dashboard_url"],
                                           ["new_reader_url", "registration_url"]],
        "reader_sessions/_login_form.html.haml" => [["new_reader_url", "registration_url"]] * 2,
        "shared/_standard_reader_parts.html.haml" => [
          [/^    (= link_to .*reader_index_url)\n    (= link_to .*reader_profile_url)$/,
           ->(m) { "    - if directory?\n      #{m[1]}\n      #{m[2]}" }]
        ],
        "readers/_reader.html.haml" => [
          ["    %td.gravatar\n      = link_to gravatar_for(reader, {:size => 18}, {:class => 'gravatar'}), reader_url(reader), :title => reader.preferred_name",
           "    %td.photo\n      = link_to reader_photo(reader, size: 18), reader_url(reader), :title => reader.preferred_name"],
          [/\n    %td\.vcard\n.*\n.*\n?/, "\n"]
        ],
        "readers/_profile.html.haml" => [
          ["= link_to reader.name, reader_url(reader, :format => :vcard), :class => 'vcard', :title => t('reader_extension.directory.vcard_link')",
           "= reader.name"]
        ],
        # The description shows once, in the body, and the link to edit it
        # only on the reader's own page (Dean, 24 Dec 2026).
        "readers/show.html.haml" => [["  - if Radiant.config['reader.show_descriptions?']\n    = @reader.description\n",
                                      "  - if Radiant.config['reader.show_descriptions?'] && @reader == current_reader\n"]],
        "readers/_links.html.haml" => [[/  %li\n    = link_to t\("reader_extension.directory.vcard_link"\).*\n?/, ""]],
        "groups/show.html.haml" => [[/    = t\('or'\)\n    = link_to t\("reader_extension.vcard_file"\).*\n    = t\('reader_extension.or_individual_card'\)\n/, ""]],
        "admin/readers/_form.html.haml" => [
          ["= render :partial => 'avatar' unless @reader.new_record?",
           "= render :partial => 'photo', :locals => {:f => f} unless @reader.new_record?"]
        ],
        # The groups admin: Remove opens a page (Dean, 28 Dec 2026); the ticks send a form, and roles
        # are edited in a Turbo frame (Dean, 19 Dec 2026); no reorder.png,
        # which neither Radiant had; the browser's drag and drop and no
        # Prototype script to even up the boxes.
        "admin/groups/_group_node.html.haml" => [
          ["image('delta')", "image('delta.svg')"],
          [/admin_group_url\(group\), :method => 'delete', :confirm => .*, :class => 'action'/, "remove_admin_group_url(group), :class => 'action'"],
          ["link_to image('reorder') + \" Reorder\"", "link_to \"Reorder\""]
        ],
        "admin/groups/show.html.haml" => [[/  - footer\.javascript do\n.*\z/m, "  - footer.javascript do\n    - nil\n"]],
        "admin/groups/reorder.html.haml" => [
          ["%li.group{:id => \"item_\#{child.id}\"}", "%li.group{:id => \"item_\#{child.id}\", :draggable => \"true\"}"],
          [/%script\n.*\n/, "= render :partial => 'radiant_reader/admin/groups/reorder_script'\n"]
        ],
        "admin/memberships/_reader.html.haml" => [
          ["= link_to reader.preferred_name, toggle_admin_membership_url(:group_id => group.id, :reader_id => reader.id),  {:class => cssclass, :id => \"toggle_reader_\#{reader.id}\"}",
           "= button_to reader.preferred_name, toggle_admin_memberships_url, :params => {:group_id => group.id, :reader_id => reader.id}, :class => cssclass, :id => \"toggle_reader_\#{reader.id}\""]
        ],
        "admin/memberships/_role.html.haml" => [[/^= link_to (.*)$/, ->(m) { "= turbo_frame_tag \"role_\#{membership.id}\" do\n  = link_to #{m[1]}" }]],
        "admin/memberships/_role_form.html.haml" => [[/\A(.*)\z/m, ->(m) { "= turbo_frame_tag \"role_\#{@membership.id}\" do\n" + m[1].gsub(/^(?=.)/, "  ") }]],
        "admin/permissions/_page.html.haml" => [
          ["= link_to page.title, toggle_admin_permission_url(:group_id => group.id, :page_id => page.id),  {:class => cssclass, :id => \"toggle_page_\#{page.id}\"}",
           "= button_to page.title, toggle_admin_permissions_url, :params => {:group_id => group.id, :page_id => page.id}, :class => cssclass, :id => \"toggle_page_\#{page.id}\""]
        ],
        "admin/readers/_password_fields.html.haml" => [[/\A.*\z/m, STIMULUS_PASSWORD_FIELDS]],
        # Messages (the old pages never showed the help partial, as their
        # regions had no edit_footer; there's a list of tags instead):
        # Rails 8's form_for; Turbo's delete; the groups popup is
        # part of the form (the new partial, so not compared), and sending
        # is a POST (Dean, 19 Dec 2026); the mail gem's headers where TMail's
        # were; no newsletter option, which the membership manager adds; the
        # sent times' colon.
        "admin/messages/index.html.haml" => [
          ["image('delta')", "image('delta.svg')"],
          [":method => :delete, :class => \"action\", :confirm => t('reader_extension.really_delete_message', :title => message.subject)",
           ":class => \"action\", :data => {:turbo_method => :delete, :turbo_confirm => t('reader_extension.really_delete_message', :title => message.subject)}"]
        ],
        "admin/messages/new.html.haml" => [
          ["= form_for :message, @message, :url", "= form_for @message, :as => :message, :url"],
          [/  - main\.edit_popups do\n.*\n/, "  - main.edit_popups do\n    - nil\n"]
        ],
        "admin/messages/edit.html.haml" => [
          ["= form_for :message, @message, :url", "= form_for @message, :as => :message, :url"],
          [/  - main\.edit_popups do\n.*\n/, "  - main.edit_popups do\n    - nil\n"]
        ],
        "admin/messages/_form.html.haml" => [
          # The functions on offer, and when each is sent (Dean, 2 Jan 2027).
          ["MessageFunction.find_all", "RadiantReader::MessageFunction.offered_to(@message)"],
          [/^( *)(%p\n *= form\.label :function_id\n.*\n)/, ->(m) { "#{m[1]}#{m[2]}#{m[1]}= render :partial => 'radiant_reader/admin/messages/when_sent'\n" }],
          ['"admin/groups/edit_access"', '"radiant_reader/admin/groups/edit_access"']
        ],
        "admin/messages/show.html.haml" => [
          ["- content_for 'page_css' do\n  - groups = Group.find(", "- content_for :page_css do\n  - groups = RadiantReader::Group.find("],
          ["Reader.in_groups(groups)\n  = css_for_readers_groups readers",
           "RadiantReader::Reader.in_any_group(groups)\n  %style{:type => \"text/css\"}= css_for_readers_groups readers"],
          ["= form_for :message, @message, :url => deliver_admin_message_path(@message), :html",
           "= form_for @message, :as => :message, :url => deliver_admin_message_path(@message), :method => :post, :html"],
          ["- @message.preview.each_header do |name, value|",
           "- @message.preview.header.fields.map { |field| [field.name.downcase, field.value] }.each do |name, value|"],
          # Escaped, as ERB does: Haml 3 didn't, so the sender's <address>
          # was read as a tag and never showed.
          ["                  = value\n", "                  = h(value)\n"],
          [/            %p\n              = radio_button_tag 'delivery', 'newsletter_and_selected_groups'.*?\n\n/m, ""],
          ['strftime("%d %b %Y at %H:%M\\"%S")', 'strftime("%d %b %Y at %H:%M:%S")'],
          ["map{|id| Group.find(id)}", "map{|id| RadiantReader::Group.find(id)}"]
        ],
        # With the nickname and country settings (Dean, 26 Dec 2026).
        "admin/reader_configuration/show.html.haml" => [["MessageFunction.find_all", "RadiantReader::MessageFunction.for_site"], NEW_SETTINGS,
                                                         # Each Edit opens its own section (Dean, 26 Dec 2026).
                                                         ["edit_admin_reader_settings_url, :method => :get", "edit_admin_reader_settings_url, :method => :get, :params => {:section => 'reader'}"]],
        "admin/reader_configuration/edit.html.haml" => [NEW_SETTINGS, ['- body_classes << "reversed"', "- body_classes << \"reversed\"\n- include_stylesheet('admin/reader')"],
                                                         [":method => :put}", ":method => :put, :class => 'reader_settings'}"]],
        # Invitations: Rails 8's form tag; each column its own field.
        "admin/group_invitations/new.html.haml" => [
          ["= form_for :group, @group, :url => admin_group_group_invitations_url(@group), :html => {:id => 'preview_form', :method => 'post'} do",
           "= form_tag admin_group_group_invitations_url(@group), :id => 'preview_form', :method => 'post', :data => {:turbo => false} do"]
        ],
        "admin/group_invitations/preview.html.haml" => [
          ["= form_for :group, @group, :url => admin_group_group_invitations_url(@group), :html => {:id => 'confirmation_form', :method => 'post'} do",
           "= form_tag admin_group_group_invitations_url(@group), :id => 'confirmation_form', :method => 'post' do"],
          ['"reader_#{i}[post_organisation]", reader.phone', '"reader_#{i}[post_organisation]", reader.post_organisation']
        ],
        "admin/readers/index.html.haml" => [
          [":method => :delete, :class => 'action', :confirm => t('reader_extension.really_delete_reader', :name => reader.preferred_name)",
           ":class => 'action', :data => {:turbo_method => :delete, " \
           ":turbo_confirm => t('reader_extension.really_delete_reader', :name => reader.preferred_name)}"],
          ["- content_for 'page_css' do\n  = css_for_readers_groups @readers",
           "- content_for :page_css do\n  %style{:type => \"text/css\"}= css_for_readers_groups @readers"],
          DOUBLE_THEAD
        ]
      }
      Array(changes[view]).reduce(source) do |text, change|
        from, to = change
        changed = if change.is_a?(Proc) then change.(text)
                  elsif to.is_a?(Proc) then text.sub(from) { to.(Regexp.last_match) }
                  else text.sub(from) { to }
                  end
        raise "#{view}: #{from.inspect} not found" if changed == text

        changed
      end
    end

    def with_old_views
      controllers = [RadiantReader::ApplicationController, *ReaderPages.admin_controllers]
      saved = controllers.to_h { [_1, _1._view_paths] }
      Haml::RailsTemplate.set_options(escape_html: false)
      controllers.each { _1.prepend_view_path(ReaderPages.old_views) }
      yield
    ensure
      saved&.each { |controller, paths| controller._view_paths = paths }
    end

    # The page as nested tags, attributes sorted, whitespace collapsed,
    # empty class and style attributes and form tokens left out (Haml 6
    # gives an empty style where Haml 3 left it out). Without_messages
    # leaves out the sign-in messages the old page never showed.
    def canonical(html, without_messages: false)
      walk = lambda do |node|
        case node
        when Nokogiri::XML::Comment then nil # the old Haml's // notes
        when Nokogiri::XML::Text then node.text.squish.presence
        when Nokogiri::XML::Element
          attributes = node.attribute_nodes.map { [_1.name, _1.value] }
                           .reject { |name, value| %w[class style].include?(name) && value.blank? }
                           .map { |name, value| name == "value" && node["name"] == "authenticity_token" ? [name, "-"] : [name, value] }
                           .sort.map { " #{_1}=#{_2.inspect}" }.join
          "<#{node.name}#{attributes}>#{node.children.filter_map(&walk).join(' ')}</#{node.name}>"
        else node.children.filter_map(&walk).join(" ")
        end
      end
      fragment = Nokogiri::HTML.fragment(html)
      # Settings the old page didn't have, tested on their own.
      fragment.css("#sign_in_settings, #group_settings").each(&:remove)
      if without_messages
        assert fragment.css("form p.haserror.message").any?, "the new page shows a message"
        fragment.css("form p.haserror.message").each(&:remove)
      end
      walk.(fragment)
    end

    # The two pages, the same; if not, the first place they differ. They
    # come as both_ways gives them: the new views' page first.
    def assert_same_page(new, old)
      return pass if old == new

      at = old.last.chars.zip(new.last.chars).index { _1 != _2 } || [old.last.size, new.last.size].min
      flunk "status #{old.first} and #{new.first}; first difference at #{at}:\n" \
            "old: ...#{old.last[[at - 200, 0].max, 400]}\nnew: ...#{new.last[[at - 200, 0].max, 400]}"
    end

    # MySQL doesn't use an id again after a rollback, so what each run makes
    # has different ids: show them as new, where a reader's or message's own
    # id is given.
    NEW_IDS = { Reader => %r{(readers/|reader_holder_|toggle_reader_|name="reader_id" type="hidden" value=")}, Message => %r{(messages/)} }.freeze

    def with_new_ids_alike(html, highest)
      highest.each do |model, id|
        model.where("id > ?", id).order(:id).ids.each_with_index do |made, index|
          html = html.gsub(/#{NEW_IDS.fetch(model)}#{made}(?!\d)/) { "#{$1}NEW_#{index + 1}" }
        end
      end
      html
    end

    # Runs the requests from the same start with each set of views.
    def both_ways(without_messages: false, &requests)
      [false, true].map do |old|
        body = nil
        highest = NEW_IDS.keys.map { [_1, _1.maximum(:id).to_i] }
        ActiveRecord::Base.transaction(requires_new: true) do
          reset!
          # Fresh copies, since the rollback leaves the ones in memory changed.
          instance_variables.map { instance_variable_get(_1) }.grep(ActiveRecord::Base).select(&:persisted?).each(&:reload)
          old ? with_old_views { instance_exec(&requests) } : instance_exec(&requests)
          body = [response.status, canonical(response.body, without_messages: without_messages && !old)]
          # The registration form's random email field name.
          body[1] = body[1].gsub(session[:email_field], "EMAIL_FIELD") if session[:email_field]
          body[1] = with_new_ids_alike(body[1], highest)
          raise ActiveRecord::Rollback
        end
        body
      end
    end
  end
end
