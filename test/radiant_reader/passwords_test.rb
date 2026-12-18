require "test_helper"

# The old hashes, checked side by side with authlogic 2.1.11's own
# providers (test/legacy/authlogic, called as the old Reader model's
# authlogic setup called them) and Radiant 1.1.4's user hash.
class PasswordsTest < Minitest::Test
  P = RadiantReader::Passwords
  LEGACY = File.expand_path("../legacy/authlogic/crypto_providers", __dir__)

  def setup
    load File.join(LEGACY, "sha512.rb")
    load File.join(LEGACY, "sha1.rb")
    # What transition_from_restful_authentication set, with no site key.
    Authlogic::CryptoProviders::Sha1.stretches = 1
  end

  CASES = [["secret", "abc123"], ["pässwörd", "Xy-_9"], ["a b c", nil], ["x" * 80, "salt"], ["5char", ""]].freeze

  def test_sha512_is_authlogics
    CASES.each do |password, salt|
      assert_equal Authlogic::CryptoProviders::Sha512.encrypt([password, salt].compact), P.sha512(password, salt)
    end
  end

  def test_sha1_is_authlogics_restful_authentication_transition_and_radiant_1s_user_hash
    CASES.each do |password, salt|
      authlogic = Authlogic::CryptoProviders::Sha1.encrypt(["", salt, password, ""].compact)
      assert_equal authlogic, P.restful_sha1(password, salt)
      radiant_1 = Digest::SHA1.hexdigest("--#{salt}--#{password}--") # Radiant 1.1.4 User#sha1
      assert_equal radiant_1, P.restful_sha1(password, salt) unless salt.nil?
    end
  end

  def test_check
    bcrypt = P.digest("secret")
    assert P.bcrypt?(bcrypt)
    assert_equal :current, P.check(bcrypt, nil, "secret")
    assert_nil P.check(bcrypt, nil, "Secret")
    assert_equal :legacy, P.check(P.sha512("secret", "s"), "s", "secret")
    assert_equal :legacy, P.check(P.restful_sha1("secret", "s"), "s", "secret")
    assert_nil P.check(P.sha512("secret", "s"), "t", "secret")
    assert_nil P.check(P.sha512("secret", "s"), "s", "secrets")
  end

  def test_blank_never_matches
    assert_nil P.check(P.sha512("", "s"), "s", "")
    assert_nil P.check(P.sha512(" ", "s"), "s", " ")
    assert_nil P.check("", "s", "secret")
    assert_nil P.check(nil, nil, "secret")
    assert_nil P.check("$2a$not-a-hash", nil, "secret")
  end

  def test_tokens
    assert_equal 20, P.friendly_token.length
    assert_match(/\A[0-9a-f]{128}\z/, P.hex_token)
    refute_equal P.friendly_token, P.friendly_token
  end
end
