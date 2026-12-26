module RadiantReader
  # Signing in and out, from the old ReaderSessionsController.
  class ReaderSessionsController < ApplicationController
    skip_before_action :require_reader

    def show
      @reader = current_reader
      respond_to do |format|
        format.html do
          if !@reader
            redirect_to reader_login_url
          elsif @reader.inactive?
            redirect_to reader_activation_url
          else
            redirect_to reader_dashboard_url
          end
        end
        format.js { render partial: "radiant_reader/accounts/controls", formats: [:html], layout: false }
      end
    end

    def new
      if current_reader
        if current_reader.activated?
          cookies[:error] = t("reader_extension.already_logged_in")
          redirect_to default_welcome_url(current_reader)
        else
          cookies[:error] = t("reader_extension.account_requires_activation")
          redirect_to reader_activation_url
        end
      else
        @reader_session = ReaderSession.new(self)
        expires_now
      end
    end

    def create
      @reader_session = ReaderSession.new(self, session_params)
      @reader_session.save do |success|
        if success
          reader = @reader_session.reader
          # The first password is kept in clear only until the first sign-in.
          if reader.activated? && reader.clear_password
            reader.clear_password = ""
            reader.save(validate: false)
          end
          respond_to do |format|
            format.html do
              flash[:notice] = "#{t('reader_extension.hello').titlecase} #{reader.preferred_name}. " \
                               "#{t('reader_extension.welcome_back')}"
              redirect_back_or_to default_welcome_url(reader)
            end
            format.js { redirect_back_with_format(:js) }
          end
        else
          # One message for an unknown reader or a wrong password, so the page
          # doesn't say which addresses have accounts (Dean, 19 Dec 2026).
          # Both fields are marked too, for the same reason, so the form
          # highlights both, with the same message on each: Radiant shows a
          # field's first message beside it, and the field's own ("This is
          # not recognised" on the email) would say which case it was.
          if @reader_session.unrecognised?
            @error = true
            %i[email password].each do |field|
              @reader_session.errors.delete(field)
              @reader_session.errors.add(field, t("reader_extension.login_unknown"))
            end
          end
          respond_to do |format|
            format.html { render action: :new }
            format.js { render action: :new, formats: [:html], layout: false }
          end
        end
      end
    end

    # Signing out also signs an admin user out of Radiant. Someone who has
    # already signed out goes to the login page too: asking them to sign in
    # first would remember this address, and sign them out again once they had.
    def destroy
      current_reader_session.destroy if set_reader
      if current_user
        session[:user_id] = nil
        @current_user = nil
      end
      redirect_to reader_login_url
    end

    private

    def session_params = params.fetch(:reader_session, {}).permit(:email, :password, :remember_me)
  end
end
