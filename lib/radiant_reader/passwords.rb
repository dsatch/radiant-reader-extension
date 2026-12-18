require "bcrypt"
require "digest"
require "openssl"
require "securerandom"

module RadiantReader
  # Reader passwords. New and changed passwords are hashed with bcrypt, as
  # Radiant 8 hashes its admin users' (Dean, 18 Dec 2026). Passwords set on
  # the old site are authlogic 2.1.11 hashes, which bcrypt can't read: they
  # are checked the way authlogic checked them, and replaced with bcrypt at
  # the reader's next sign-in, so nobody has to reset their password.
  #
  # The old Reader model used authlogic's defaults: SHA-512 of the password
  # and salt, hashed 20 times, and, for readers copied from Radiant 1 admin
  # users (transition_from_restful_authentication), SHA-1 of
  # "--salt--password--" once, Radiant 1's own user hash.
  module Passwords
    # bcrypt reads only the first 72 bytes of a password.
    MAX_BYTES = 72

    module_function

    def digest(password) = BCrypt::Password.create(password).to_s

    def bcrypt?(crypted) = crypted.to_s.start_with?("$2")

    # Whether the attempt matches the stored hash: :current for a bcrypt
    # hash, :legacy for an old authlogic one (to replace with bcrypt), or
    # nil. As before, a blank attempt or hash never matches.
    def check(crypted, salt, attempt)
      return nil if Accounts.blank?(attempt) || Accounts.blank?(crypted)

      if bcrypt?(crypted)
        begin
          BCrypt::Password.new(crypted) == attempt ? :current : nil
        rescue BCrypt::Errors::InvalidHash
          nil
        end
      elsif same?(sha512(attempt, salt), crypted) || same?(restful_sha1(attempt, salt), crypted)
        :legacy
      end
    end

    # authlogic's Sha512 provider, as the old model used it.
    def sha512(password, salt)
      digest = [password, salt].compact.join
      20.times { digest = Digest::SHA512.hexdigest(digest) }
      digest
    end

    # authlogic's Sha1 provider in restful_authentication transition mode
    # (no site key, so one pass), as the old model used it.
    def restful_sha1(password, salt) = Digest::SHA1.hexdigest(["", salt, password, ""].compact.join("--"))

    def same?(a, b) = a.bytesize == b.bytesize && OpenSSL.fixed_length_secure_compare(a, b)

    # authlogic's tokens: friendly ones for the perishable (emailed link)
    # and single access tokens and for random passwords, a long hex one
    # for the persistence token.
    def friendly_token = SecureRandom.urlsafe_base64(15)
    def hex_token = SecureRandom.hex(64)
  end
end
