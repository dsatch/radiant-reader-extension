module RadiantReader
  # What the reader's admin controllers share. They are Radiant admin
  # controllers: for administrators only, as before, rendered in Radiant's
  # admin layout, with Radiant's own route helpers rather than the engine's
  # (their routes are drawn among Radiant's; see AdminRoutes).
  module AdminPages
    extend ActiveSupport::Concern

    included do
      include Rails.application.routes.url_helpers
      helper RadiantReader::ReaderHelper, RadiantReader::AdminHelper
      # A form sent without Radiant's token is refused before anything else.
      # Radiant's own check comes after its sign-in check and only empties
      # the session, so a signed-in admin's request without the token would
      # still go through.
      protect_from_forgery with: :exception, prepend: true
      require_role :admin, denied_url: { controller: "/admin/pages", action: "index" },
                           denied_message: "You must be an administrator to add or modify readers"
    end

    private

    # Radiant's resource controllers name things after the model: @reader,
    # params[:reader], edit_admin_reader_path. Without the engine's prefix.
    def model_name = model_class.model_name.element.camelize
  end
end
