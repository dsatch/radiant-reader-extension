module RadiantReader
  # Somebody asking, before signing in, for an email: a code to sign in
  # with, or how to set a new password (Dean, 30 Dec 2026).
  #
  # One is kept whether or not the address is a reader's, and the reader is
  # looked for later, in EmailRequestJob, so that neither the page nor the
  # time it takes says which addresses have accounts.
  #
  # The address, the internet address, the browser and the code are kept
  # only as digests. A code works once, for 15 minutes, in the browser that
  # asked for it, and five wrong tries end it. Requests are counted here
  # rather than in Rails' cache, since guessing is only hopeless while the
  # number of codes is limited. They're deleted after an hour.
  class EmailRequest < ::ActiveRecord::Base
    self.table_name = "reader_email_requests"

    SIGN_IN_CODE = "sign_in_code".freeze
    PASSWORD_RESET = "password_reset".freeze

    MINUTES = 15
    TRIES = 5
    KEPT_FOR = 1.hour
    PER_ADDRESS = 5 # an hour
    PER_IP = 20     # an hour: people at a meeting may share a connection

    belongs_to :reader, class_name: "RadiantReader::Reader", optional: true

    class << self
      # Records the request and has it answered, or gives nil if there have
      # been too many. browser: something only the asking browser knows.
      def make(purpose, email:, ip:, browser: nil)
        email = tidy(email)
        address_digest = digest("address", email)
        ip_digest = digest("ip", InternetAddress.network(ip))
        where(created_at: ...KEPT_FOR.ago).delete_all
        recent = where(purpose:, created_at: KEPT_FOR.ago..)
        return if recent.where(address_digest:).count >= PER_ADDRESS || recent.where(ip_digest:).count >= PER_IP

        request = create!(purpose:, address_digest:, ip_digest:, expires_at: MINUTES.minutes.from_now,
                          browser_digest: (digest("browser", browser) if browser))
        EmailRequestJob.perform_later(request.id, email)
        request
      end

      # Checks a code: gives the reader, :wrong, or :over when there's no
      # code to try any more. The try is counted before the code is looked
      # at, and the code is cleared as it's used, each in one step, so
      # sending many at once gains nothing.
      def check(code, browser:)
        request = find_by(purpose: SIGN_IN_CODE, browser_digest: digest("browser", browser)) or return :over
        current = where(id: request.id, tries: ...TRIES, expires_at: Time.current..)
        return :over unless current.update_all("tries = tries + 1") == 1

        request.reload
        unless request.code?(code)
          return request.tries >= TRIES ? :over : :wrong
        end

        used = where(id: request.id, code_digest: request.code_digest).update_all(code_digest: nil, tries: TRIES)
        (request.reader if used == 1) || :over
      end

      def tidy(email) = email.to_s.strip.downcase

      # Typed however it's capitalised.
      def reader_for(email) = email.present? ? Reader.where("LOWER(email) = ?", email).first : nil

      def digest(kind, text)
        OpenSSL::HMAC.hexdigest("SHA256", Rails.application.secret_key_base, "radiant_reader/#{kind}/#{text}")
      end
    end

    # A new six-digit code for a reader. It's given here and never kept.
    def code_for(reader)
      code = format("%06d", SecureRandom.random_number(1_000_000))
      update!(reader:, code_digest: digest_of(code))
      code
    end

    # Spaces and dashes in it don't matter.
    def code?(typed)
      code_digest.present? && ActiveSupport::SecurityUtils.secure_compare(code_digest, digest_of(typed.to_s.gsub(/[\s-]/, "")))
    end

    private

    def digest_of(code) = self.class.digest("code/#{id}", code)
  end
end
