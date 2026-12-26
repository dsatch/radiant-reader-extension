module RadiantReader
  # Activating an account, from the old ReaderActivationsController. Not
  # really an activation record: new sends the activation message to the
  # signed-in reader, update activates the reader whose id and token the
  # emailed link gives, and show says to check for the email.
  class ReaderActivationsController < ApplicationController
    skip_before_action :require_reader
    before_action :authenticate_reader, only: :update
    before_action :check_reader_inactive

    def show
      expires_now
      render
    end

    def new
      if current_reader
        @reader = current_reader
        @reader.send_activation_message
        flash[:notice] = t("reader_extension.activation_message_sent")
      end
      expires_now
      render action: "show"
    end

    def update
      if @reader
        @reader.activate!
        self.current_reader = @reader
        flash[:notice] = t("reader_extension.address_confirmed")
        # Their account page, not a group's (Dean, 26 December 2026).
        redirect_to reader_dashboard_url
      else
        @error = t("reader_extension.please_check_message")
        expires_now
        render action: "show"
      end
    end

    protected

    # The token doesn't expire, as before.
    def authenticate_reader
      @reader = Reader.find_by(id: params[:id], perishable_token: scalar_param(:activation_code))
    end

    def check_reader_inactive
      return unless @reader&.activated?

      flash[:notice] = "#{t('reader_extension.hello').titlecase} #{@reader.preferred_name}! " \
                       "#{t('reader_extension.already_active')}"
      redirect_back_or_to reader_dashboard_url
    end
  end
end
