module RadiantReader
  module Admin
    # The reader's settings page, from the old
    # Admin::ReaderConfigurationController: Radiant's settings controller
    # with the reader's own pages, for admins only, as before (Radiant's
    # own lets anyone signed in see its settings).
    class ReaderConfigurationController < ::Admin::ConfigurationController
      include AdminPages

      # Radiant's own check on edit and update sends others to its settings
      # page by a relative address, which from here names no route; the
      # reader's admin check runs first, so it's never reached.
      prepend_before_action do
        unless current_user&.has_role?(:admin)
          flash[:error] = "You must be an administrator to add or modify readers"
          redirect_to main_app.admin_pages_path
        end
      end
    end
  end
end
