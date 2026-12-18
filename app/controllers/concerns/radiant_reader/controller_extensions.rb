module RadiantReader
  # What every Radiant controller gains, from the old
  # lib/controller_extensions.rb: the signed-in reader, the admin user's
  # reader, going back to where the reader was, and the sign-in, activation
  # and access denied pages a ReaderError leads to.
  module ControllerExtensions
    extend ActiveSupport::Concern

    included do
      rescue_from RadiantReader::ReaderError::AccessDenied, with: :access_denied
      rescue_from RadiantReader::ReaderError::LoginRequired, with: :login_required
      rescue_from RadiantReader::ReaderError::ActivationRequired, with: :activation_required

      before_action :set_reader_for_user
      before_action :set_reader
      helper_method :current_reader_session, :current_reader, :current_reader=
    end

    protected

    def current_reader_session
      return @current_reader_session if @current_reader_session.is_a?(RadiantReader::ReaderSession)

      @current_reader_session = RadiantReader::ReaderSession.find(self)
      RadiantReader::Reader.current = @current_reader_session.record if @current_reader_session
      @current_reader_session
    end

    attr_writer :current_reader_session

    def current_reader
      current_reader_session&.record
    end

    def current_reader=(reader)
      if reader.is_a?(RadiantReader::Reader)
        @current_reader_session = RadiantReader::ReaderSession.create!(reader, self)
      else
        current_reader_session&.destroy
      end
    end

    # An admin user signed in to Radiant is signed in as their reader,
    # unless that reader is already signed in. The old code signed them in
    # again on every request, counting a login each time and renewing the
    # token in their emailed links; as Dean decided (19 Dec 2026), only a
    # real sign-in counts now.
    def set_reader_for_user
      return unless current_user

      reader = RadiantReader::Reader.for_user(current_user)
      @current_reader_session = RadiantReader::ReaderSession.create!(reader, self) unless current_reader == reader
    end

    def set_reader
      RadiantReader::Reader.current = current_reader
    end

    def store_location!(location = request.fullpath)
      session[:return_to] = location
    end

    def redirect_back
      return false unless session[:return_to]

      redirect_to session[:return_to]
      session[:return_to] = nil
      true
    end

    # Back to the stored location, or else to the default. (This replaces
    # Rails' own redirect_back_or_to, which goes back to the referring page,
    # in Radiant's controllers; Radiant doesn't use it.)
    def redirect_back_or_to(default, **_options)
      redirect_back or redirect_to(default)
    end

    def redirect_back_with_format(format = "html")
      address = session[:return_to]
      previous_format = File.extname(address).delete_prefix(".")
      unless previous_format.blank? || previous_format == format.to_s
        raise StandardError, "Can't add format to an already formatted url: #{address}"
      end

      redirect_to "#{address}.#{format}" # needed for signing in inline
    end

    def login_required(error)
      @message = error.message
      store_location!
      respond_to do |format|
        format.html do
          flash[:explanation] = t("reader_extension.reader_required")
          flash[:notice] = error.message
          redirect_to radiant_reader.reader_login_url
        end
        format.js do
          @inline = true
          render partial: "radiant_reader/reader_sessions/login_form", formats: [:html]
        end
      end
    end

    def activation_required(error)
      @message = error.message
      respond_to do |format|
        format.html do
          flash[:explanation] = t("reader_extension.activation_required")
          redirect_to radiant_reader.reader_activation_url
        end
        format.js do
          @inline = true
          render partial: "radiant_reader/reader_activations/activation_required", formats: [:html]
        end
      end
    end

    def access_denied(error)
      @message = error.message
      respond_to do |format|
        format.html do
          flash[:explanation] = t("reader_extension.access_denied")
          flash[:notice] = error.message
          render template: "radiant_reader/shared/not_allowed"
        end
        format.js { render plain: @message, status: 403 }
      end
    end
  end
end
