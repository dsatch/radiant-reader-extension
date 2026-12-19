module RadiantReader
  # From the old lib/site_controller_extensions.rb: before Radiant shows a
  # page, a page for some groups asks a visitor to sign in, an inactive
  # reader to activate, and turns away a reader in none of its groups.
  # The errors become those pages in ControllerExtensions. Prepended to
  # ::SiteController by the engine.
  module SiteControllerExtensions
    private

    def find_page(url)
      page = super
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
        assigns: { message: @message, radiant_layout: Radiant::Config["reader.layout"] }
      )
    end
  end
end
