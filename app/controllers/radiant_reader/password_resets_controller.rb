module RadiantReader
  # Resetting a forgotten password, from the old PasswordResetsController:
  # new asks for the email address, create sends the reset message (or the
  # activation message to a reader not yet activated), edit asks for the
  # new password once the emailed link's id and code are right, and update
  # sets it and signs the reader in.
  #
  # Since 30 Dec 2026 (Dean), create says the same whether or not the
  # address is a reader's, and only so many are sent an hour (EmailRequest).
  class PasswordResetsController < ApplicationController
    skip_before_action :require_reader
    before_action :get_reader, only: %i[edit update]

    def new
      render
    end

    def create
      @email = scalar_param(:email).to_s.strip
      if !EmailAddress.valid?(@email)
        @error = t("reader_extension.sign_in_code_email_needed")
        render action: :new, status: :unprocessable_entity
      elsif EmailRequest.make(EmailRequest::PASSWORD_RESET, email: @email, ip: request.remote_ip)
        render
      else
        @error = t("reader_extension.too_many_email_requests")
        render action: :new, status: :too_many_requests
      end
    end

    def edit
      if logged_in?
        @error = flash[:error] = t("reader_extension.already_logged_in")
        render action: :new
      else
        @error = flash[:error] = t("reader_extension.reset_not_found") unless @reader
        render
      end
    end

    def update
      if @reader
        passwords = params.fetch(:reader, {})
        @reader.password = passwords[:password]
        @reader.password_confirmation = passwords[:password_confirmation]
        # Whoever has the emailed link may not be who logs in to Radiant's
        # admin, so an admin user's password there stays as it was (Dean,
        # 30 Dec 2026).
        @reader.keep_user_password = true
        # Somebody locked out by wrong passwords can sign in with the new one.
        @reader.failed_login_count = 0
        if @reader.save
          self.current_reader = @reader
          flash[:notice] = t("reader_extension.password_updated_notice")
          redirect_to default_welcome_url(@reader)
        else
          flash[:error] = t("reader_extension.password_mismatch")
          render action: :edit
        end
      else
        flash[:error] = t("reader_extension.reset_not_found")
        render action: :edit # without @reader, this goes back to the form for the code
      end
    end

    private

    def get_reader
      @reader = Reader.find_by(id: params[:id], perishable_token: scalar_param(:confirmation_code))
    end
  end
end
