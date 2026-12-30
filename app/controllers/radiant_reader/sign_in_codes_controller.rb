module RadiantReader
  # Signing in with a code sent by email, instead of a password (Dean,
  # 30 Dec 2026): new asks for the email address, create has a code sent
  # (EmailRequest), show asks for the code and update signs the reader in.
  # The pages are the same whether or not the address has an account.
  #
  # The session keeps the address typed and a key which ties the code to
  # this browser.
  class SignInCodesController < ApplicationController
    include EmailedSignIn

    skip_before_action :require_reader
    before_action :check_allowed, :leave_unless_signed_out

    def new
      @email = session[:sign_in_email]
      expires_now
    end

    def create
      @email = scalar_param(:email).to_s.strip
      return ask_again("sign_in_code_email_needed") unless EmailAddress.valid?(@email)

      key = SecureRandom.hex(16)
      return ask_again("too_many_email_requests", :too_many_requests) unless
        EmailRequest.make(EmailRequest::SIGN_IN_CODE, email: @email, ip: request.remote_ip, browser: key)

      session[:sign_in_email] = @email
      session[:sign_in_key] = key
      redirect_to reader_sign_in_code_url
    end

    def show
      return redirect_to new_reader_sign_in_code_url unless session[:sign_in_key]

      @email = session[:sign_in_email]
      expires_now
    end

    def update
      @email = session[:sign_in_email]
      return ask_again("sign_in_code_over") unless (key = session[:sign_in_key])

      result = EmailRequest.check(scalar_param(:sign_in_code), browser: key)
      case result
      when Reader then sign_in(result)
      when :wrong
        @error = t("reader_extension.sign_in_code_wrong")
        render :show, status: :unprocessable_entity
      else
        session.delete(:sign_in_key)
        ask_again("sign_in_code_over")
      end
    end

    private

    def check_allowed
      redirect_to reader_login_url unless sign_in_codes?
    end

    def leave_unless_signed_out = performed? || leave_if_signed_in

    def ask_again(message, status = :unprocessable_entity)
      @error = t("reader_extension.#{message}")
      render :new, status:
    end

    # The code came to the reader's own address, so it also confirms the
    # address, and lets in somebody locked out by wrong passwords.
    def sign_in(reader)
      session.delete(:sign_in_key)
      session.delete(:sign_in_email)
      confirmed = reader.inactive?
      reader.activate! if confirmed
      reader.failed_login_count = 0
      signing_in = ReaderSession.new(self, reader)
      signing_in.remember_me = scalar_param(:remember_me)
      signing_in.save || raise(ReaderSession::Invalid, signing_in.errors.full_messages.join(", "))
      self.current_reader_session = signing_in
      if confirmed
        flash[:notice] = t("reader_extension.address_confirmed")
        redirect_to reader_dashboard_url
      else
        forget_first_password(reader)
        welcome_back(reader)
      end
    end
  end
end
