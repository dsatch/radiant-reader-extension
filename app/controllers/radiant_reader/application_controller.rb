module RadiantReader
  # The reader's pages, from the old ReaderActionController: open to
  # everyone, rendered in the Radiant layout named by the reader.layout
  # setting, with a signed-in reader needed for anything but index and
  # show.
  class ApplicationController < ::ApplicationController
    include Radiant::Pagination::Controller

    helper RadiantReader::ReaderHelper
    helper_method :logged_in?, :logged_in_user?, :logged_in_admin?

    skip_login_required

    before_action :require_reader, except: %i[index show]

    radiant_layout { |_controller| Radiant::Config["reader.layout"] }

    def logged_in? = (true if current_reader)
    def logged_in_user? = (true if logged_in? && current_reader.is_user?)
    # The old code called admin?, which readers don't have.
    def logged_in_admin? = (true if logged_in_user? && current_reader.is_admin?)

    def permission_denied
      session[:return_to] ||= request.referer
      @title = flash[:error] || t("reader_extension.permission_denied")
      render
    end

    def default_welcome_url(reader = nil)
      reader&.home_url || reader_dashboard_url
    end

    protected

    # A parameter that must be text; anything else counts as missing, as a
    # missing one found no reader before.
    def scalar_param(name) = (value = params[name]).is_a?(String) ? value : nil

    def require_reader
      return if set_reader

      store_location!
      raise ReaderError::LoginRequired, t("reader_extension.please_log_in")
    end

    def require_activated_reader
      return if current_reader&.activated?

      raise ReaderError::ActivationRequired, t("reader_extension.activation_required")
    end

    def require_no_reader
      return unless set_reader

      store_location!
      flash[:notice] = t("reader_extension.please_log_out")
      redirect_back_or_to url_for(current_reader)
    end
  end
end
