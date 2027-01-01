# Radiant loads this itself before the gems; required here too so the
# gem can load on its own.
require "radiant/extension"
require "radiant_reader/editor_forms"
require "radiant_layouts"

module RadiantReader
  # The reader extension as a Radiant extension (Rails engine). Its models,
  # controllers and routes live under RadiantReader, so they can't clash
  # with Radiant's or another extension's.
  class Engine < Rails::Engine
    include Radiant::Extension
    isolate_namespace RadiantReader

    extension_name "Reader"
    description    "Site visitors who sign in: reader accounts, groups, " \
                   "group-only pages and messages to readers."
    version        RadiantReader::VERSION
    url            "https://github.com/dsatch/radiant-reader-extension"

    # Where the reader reaches into Radiant's own classes. Every such use is
    # listed here, so a change in Radiant (such as #467's namespacing) is
    # found in one place:
    # - User gains a reader account (RadiantReader::UserLink).
    # - Group, Permission and Reader link to ::User, ::Page and Radiant's
    #   UserActionStamps and Radiant::Config.
    # - Pages have groups (RadiantReader::GroupedPage), and ::SiteController
    #   checks them before showing a page (SiteControllerExtensions). The
    #   page form and page tree show them (Regions.add_to_pages), and the
    #   layouts gem's RailsPage is never cached (GroupedRailsPage).
    # - The reader's Radius tags are added to ::Page, as Radiant's extension
    #   docs describe. MessagePage is a ::Page, rendered with ::Layout.
    #   Outside email, its r:site calls Radiant's own (TagEnvironment#radiant_tag).
    # - Every Radiant controller (::ApplicationController) knows the
    #   signed-in reader (RadiantReader::ControllerExtensions), and the
    #   reader's own controllers are Radiant ones, using its admin sign-in
    #   (current_user, skip_login_required) and pagination.
    # - The reader's routes go ahead of Radiant's, since Radiant's last route
    #   serves every other address as a page. Radiant has no way yet for an
    #   extension to add routes, so the engine is mounted at the root from
    #   here. The admin pages' routes are drawn among Radiant's own, so
    #   they use Radiant's admin layout and route helpers.
    # - Its pages render in Radiant layouts with the radiant_layouts gem.
    nav "Readers" do |tab|
      tab.add_item "Readers", "/admin/readers"
      tab.add_item "Groups", "/admin/readers/groups"
      tab.add_item "Messages", "/admin/readers/messages"
      tab.add_item "Settings", "/admin/reader_settings"
    end
    nav "Settings" do |tab|
      tab.add_item "Readers", "/admin/reader_settings"
    end

    # Kept out of the logs: passwords, and the codes that do for one.
    initializer "radiant_reader.log_filters" do |app|
      app.config.filter_parameters += %i[passw sign_in_code confirmation_code activation_code]
    end

    initializer "radiant_reader.routes" do |app|
      app.routes.prepend do
        RadiantReader::AdminRoutes.draw(self)
        mount RadiantReader::Engine, at: "/"
      end
    end

    config.to_prepare do
      ::User.include(RadiantReader::UserLink) unless ::User < RadiantReader::UserLink
      unless ::ApplicationController < RadiantReader::ControllerExtensions
        ::ApplicationController.include(RadiantReader::ControllerExtensions)
      end
      RadiantReader::Tags.define_on_page(::Page) { |page| RadiantReader::TagEnvironment.new(page) }
      ::Page.include(RadiantReader::GroupedPage) unless ::Page < RadiantReader::GroupedPage
      ::RailsPage.prepend(RadiantReader::GroupedRailsPage) if defined?(::RailsPage) && !(::RailsPage < RadiantReader::GroupedRailsPage)
      unless ::SiteController < RadiantReader::SiteControllerExtensions
        ::SiteController.prepend(RadiantReader::SiteControllerExtensions)
      end
      RadiantReader::Regions.install
      RadiantReader::Settings.register
      EditorForms.add
    end

    # A path setting for the routes, or its default if it's blank or the
    # settings table isn't there yet (as when a new site is set up).
    def self.path_setting(key, default)
      Radiant::Config[key].presence || default
    rescue ActiveRecord::ActiveRecordError
      default
    end
  end
end
