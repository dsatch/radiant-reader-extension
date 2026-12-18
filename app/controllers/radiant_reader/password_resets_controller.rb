module RadiantReader
  # Resetting a forgotten password, from the old PasswordResetsController:
  # new asks for the email address, create sends the reset message (or the
  # activation message to a reader not yet activated), edit asks for the
  # new password once the emailed link's id and code are right, and update
  # sets it and signs the reader in.
  class PasswordResetsController < ApplicationController
    skip_before_action :require_reader
    before_action :get_reader, only: %i[edit update]

    def new
      render
    end

    def create
      @forgetter = Reader.find_by(email: scalar_param(:email))
      if @forgetter
        if @forgetter.activated?
          @forgetter.send_password_reset_message
          render
        else
          @forgetter.send_activation_message
          redirect_to new_reader_activation_url
        end
      else
        @error = flash[:error] = t("reader_extension.email_unknown")
        render action: :new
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
