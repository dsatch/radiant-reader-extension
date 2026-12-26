require "ostruct"

module RadiantReader
  # The account pages' regions, from the old lib/reader_admin_ui.rb, so a
  # site or another extension can add its own partials to them, as Radiant's
  # admin pages allow: Radiant::AdminUI.instance.account.edit.add(:form,
  # "my_fields"). Partials named with a folder are found from the view
  # paths' root, so the engine's own are given in full.
  #
  # The Gravatar partials are gone from edit, new and edit_profile, as Dean
  # decided (19 Dec 2026); the profile form has a field for readers' own
  # photos instead.
  # Changing the email address or password now needs the current password,
  # also as Dean decided, so the account form has a field for it.
  #
  # Since 26 December 2026 the account page shows the reader's contact
  # details, in its main part, as few sites' layouts show a sidebar; the
  # account form is only for the email address and password, with the names
  # on the profile form; and the registration form has its own regions. It
  # asks for a name, email address and password. Its form can also show edit_phone, edit_mobile and edit_address, which
  # another extension can add by name.
  module Regions
    def self.account
      OpenStruct.new.tap do |account|
        account.dashboard = Radiant::AdminUI::RegionSet.new do |dashboard|
          dashboard.main.concat %w[radiant_reader/dashboard/welcome radiant_reader/dashboard/confirm_address
                                   radiant_reader/dashboard/contact_details
                                   radiant_reader/dashboard/groups radiant_reader/dashboard/messages]
          dashboard.sidebar.concat []
        end
        account.index = Radiant::AdminUI::RegionSet.new do |index|
          index.main.concat %w[radiant_reader/readers/directory]
        end
        account.show = Radiant::AdminUI::RegionSet.new do |show|
          show.main.concat %w[radiant_reader/readers/memberships radiant_reader/readers/description]
          show.sidebar.concat %w[radiant_reader/readers/profile]
        end
        account.edit = Radiant::AdminUI::RegionSet.new do |edit|
          edit.main.concat %w[preamble form]
          edit.form.concat %w[edit_email edit_password edit_current_password buttons]
        end
        account.edit_profile = Radiant::AdminUI::RegionSet.new do |edit_profile|
          edit_profile.main.concat %w[preamble profile_form]
          edit_profile.profile_form.concat %w[edit_honorific edit_name edit_photo edit_dob edit_phone edit_mobile edit_address
                                              edit_shareability buttons]
        end
        # The access denied page: the groups that may see the page, which
        # another extension can add to, such as with a way to subscribe.
        account.not_allowed = Radiant::AdminUI::RegionSet.new do |not_allowed|
          not_allowed.access.concat %w[radiant_reader/shared/groups_with_access]
        end
        account.new = Radiant::AdminUI::RegionSet.new do |new|
          new.main.concat %w[registration_words preamble form]
          new.form.concat %w[edit_name edit_email edit_password buttons]
        end
      end
    end

    # The admin pages' regions, also from lib/reader_admin_ui.rb. The
    # Gravatar on the reader form is the reader's photo now, with a box for
    # admins to remove it (Dean, 19 Dec 2026); it isn't a region, as the
    # Gravatar wasn't.
    def self.reader
      OpenStruct.new.tap do |reader|
        reader.edit = Radiant::AdminUI::RegionSet.new do |edit|
          edit.main.concat %w[edit_header edit_form]
          edit.form.concat %w[edit_name edit_email edit_nickname edit_password edit_dob edit_address edit_phone
                              edit_description edit_notes]
          edit.form_additions.concat %w[reader_groups]
          edit.form_bottom.concat %w[edit_timestamp edit_buttons]
        end
        reader.index = Radiant::AdminUI::RegionSet.new do |index|
          index.thead.concat %w[title_header email_header groups_header description_header modify_header]
          index.tbody.concat %w[title_cell email_cell groups_cell description_cell modify_cell]
          index.bottom.concat %w[buttons]
        end
        reader.remove = reader.index
        reader.new = reader.edit
      end
    end

    def self.reader_configuration
      OpenStruct.new.tap do |reader_configuration|
        reader_configuration.show = Radiant::AdminUI::RegionSet.new do |show|
          show.settings.concat %w[administration]
          show.messages.concat %w[administration]
        end
        reader_configuration.edit = Radiant::AdminUI::RegionSet.new do |edit|
          edit.main.concat %w[edit_header edit_form]
          edit.form.concat %w[edit_registration edit_sender]
          edit.form_bottom.concat %w[edit_buttons]
        end
      end
    end

    def self.message
      OpenStruct.new.tap do |message|
        message.edit = Radiant::AdminUI::RegionSet.new do |edit|
          edit.main.concat %w[edit_header edit_form edit_popups]
          edit.form.concat %w[edit_subject edit_body edit_function edit_groups]
          edit.form_bottom.concat %w[edit_tag_reference edit_timestamp edit_buttons]
        end
        message.index = Radiant::AdminUI::RegionSet.new do |index|
          index.thead.concat %w[subject_header function_header groups_header sent_header modify_header]
          index.tbody.concat %w[subject_cell function_cell groups_cell sent_cell modify_cell]
          index.bottom.concat %w[buttons]
        end
        message.show = Radiant::AdminUI::RegionSet.new do |show|
          show.header.concat %w[title]
          show.preview.concat %w[headers body buttons]
          show.delivery.concat %w[function options]
          show.footer.concat %w[notes]
        end
        message.new = message.edit
      end
    end

    def self.group
      OpenStruct.new.tap do |group|
        group.edit = Radiant::AdminUI::RegionSet.new do |edit|
          edit.main.concat %w[edit_header edit_form]
          edit.form.concat %w[edit_group edit_timestamp edit_buttons]
        end
        group.show = Radiant::AdminUI::RegionSet.new do |show|
          show.header.concat %w[title]
          show.main.concat %w[messages pages members]
          show.footer.concat %w[notes javascript]
        end
        group.index = Radiant::AdminUI::RegionSet.new do |index|
          index.thead.concat %w[name_header home_header members_header pages_header modify_header]
          index.tbody.concat %w[name_cell home_cell members_cell pages_cell modify_cell]
          index.bottom.concat %w[buttons]
        end
        group.remove = group.index
        group.new = group.edit
      end
    end

    # The reader's additions to Radiant's page screens, as before: the
    # page form's Access link and its groups popup (one partial now, part
    # of the form), and the page tree's Access column.
    PAGE_ADDITIONS = [
      [:edit, :layout, "radiant_reader/admin/groups/edit_access", {}],
      [:index, :sitemap_head, "radiant_reader/admin/pages/groups_column_header", { before: "actions_column_header" }],
      [:index, :node, "radiant_reader/admin/pages/groups_column", { before: "actions_column" }]
    ].freeze

    def self.add_to_pages(admin = ::Radiant::AdminUI.instance)
      PAGE_ADDITIONS.each do |set, region, partial, options|
        regions = admin.page.public_send(set)
        regions.add(region, partial, options) unless regions[region].include?(partial)
      end
    end

    SETS = { account: :accounts, reader: :readers, reader_configuration: :reader_configurations,
             message: :messages, group: :groups }.freeze

    # Adds the reader's regions to Radiant's admin UI, once. Region sets are
    # found by controller name, so each has its plural too.
    def self.install(admin = ::Radiant::AdminUI.instance)
      SETS.each do |name, plural|
        next if admin.respond_to?(name)

        ::Radiant::AdminUI.class_eval do
          attr_accessor name
          alias_method plural, name
        end
      end
      SETS.each_key { |name| admin.public_send(name) || admin.public_send(:"#{name}=", public_send(name)) }
      add_to_pages(admin)
    end
  end
end
