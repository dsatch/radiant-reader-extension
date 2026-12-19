module RadiantReader
  # From the old lib/site_controller_extensions.rb: before Radiant shows a
  # page, a page for some groups asks a visitor to sign in, an inactive
  # reader to activate, and turns away a reader in none of its groups,
  # naming those the reader may see (Dean, 19 Dec 2026). The errors become those pages in ControllerExtensions. Prepended to
  # ::SiteController by the engine.
  module SiteControllerExtensions
    private

    def find_page(url)
      page = super
      @denied_page = page
      case page && page.reader_access(current_reader)
      when :login_required then raise ReaderError::LoginRequired, t("reader_extension.page_not_public")
      when :activation_required then raise ReaderError::ActivationRequired, t("reader_extension.page_not_public")
      when :access_denied then raise ReaderError::AccessDenied, t("reader_extension.page_permission_denied")
      end
      page
    end

    # The access denied page, as on the reader's own pages: rendered by the
    # reader's controller, in the reader's layout, with its helpers, which
    # Radiant's SiteController doesn't have.
    def access_denied(error)
      return super unless request.format.html?

      @message = error.message
      flash[:explanation] = t("reader_extension.access_denied")
      flash[:notice] = error.message
      render html: RadiantReader::ApplicationController.renderer.new(request.env).render(
        template: "radiant_reader/shared/not_allowed", layout: "radiant",
        assigns: { message: @message, radiant_layout: Radiant::Config["reader.layout"],
                   groups_with_access: groups_with_access(@denied_page) }
      )
    end

    # The groups the reader would need to join to see the page (those of
    # each level, the page or a page above it, that doesn't let them in),
    # that the reader may see by the reader.directory_visibility setting
    # (Dean, 19 and 20 Dec 2026).
    def groups_with_access(page)
      missing = Permissions.page_missing_group_ids(page.group_chain, current_reader&.group_ids)
      Group.visible_to(current_reader).where(id: missing)
    end
  end
end
