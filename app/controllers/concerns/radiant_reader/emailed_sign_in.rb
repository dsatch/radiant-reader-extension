module RadiantReader
  # What the sign-in, code and password reset pages share.
  module EmailedSignIn
    extend ActiveSupport::Concern

    included { helper_method :sign_in_codes? }

    protected

    def sign_in_codes? = !!Radiant::Config["reader.sign_in_codes?"]

    # A signed-in reader has no use for the sign-in pages.
    def leave_if_signed_in
      return unless current_reader

      activated = current_reader.activated?
      cookies[:error] = t(activated ? "reader_extension.already_logged_in" : "reader_extension.account_requires_activation")
      redirect_to activated ? default_welcome_url(current_reader) : reader_activation_url
    end

    # The first password is kept in clear only until the first sign-in.
    def forget_first_password(reader)
      return unless reader.activated? && reader.clear_password

      reader.clear_password = ""
      reader.save(validate: false)
    end

    def welcome_back(reader)
      flash[:notice] = "#{t('reader_extension.hello').titlecase} #{reader.preferred_name}. " \
                       "#{t('reader_extension.welcome_back')}"
      redirect_back_or_to default_welcome_url(reader)
    end
  end
end
