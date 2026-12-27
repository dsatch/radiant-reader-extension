require "ipaddr"
require "openssl"

module RadiantReader
  # Two checks on registering that people don't notice (Dean, 27 December
  # 2026): a form sent within a few seconds of being shown, and too many
  # new accounts from one internet address in an hour.
  #
  # Both numbers are on the reader's settings page: blank or 0 does without
  # the check. Tests that register people at once set enabled to false.
  module RegistrationLimits
    singleton_class.attr_accessor :enabled

    self.enabled = true

    module_function

    def seconds = setting("reader.registration_seconds")
    def per_hour = setting("reader.registrations_per_hour")

    # nil when it's off. Anything but a number counts as the default, so
    # that a slip doesn't turn the check off.
    def setting(key)
      return unless enabled

      value = Radiant::Config[key]&.strip
      value = Settings::DEFINITIONS.dig(key, :default).to_s unless value && value.match?(/\A\d*\z/)
      value.to_i if value.to_i.positive?
    end

    # shown_at is when the form was first shown, in seconds, or nil if
    # that isn't known.
    def too_quick?(shown_at) = !!(seconds && shown_at && Time.now.to_i - shown_at.to_i < seconds)

    def reached?(address) = !!(per_hour && Rails.cache.read(key(address), raw: true).to_i >= per_hour)

    # Counts an account made. Mistakes in the form aren't counted.
    def count(address)
      Rails.cache.increment(key(address), 1, expires_in: 1.hour, raw: true) if per_hour
    end

    # One for each address and hour of the clock. The address isn't kept,
    # only a code made from it. A home or office has a whole /64 of the
    # newer, longer addresses, so those are counted together.
    def key(address)
      ip = IPAddr.new(address.to_s)
      ip = ip.mask(64) if ip.ipv6? && !ip.ipv4_mapped?
      code = OpenSSL::HMAC.hexdigest("SHA256", Rails.application.secret_key_base, ip.to_s)
      "radiant_reader/registrations/#{Time.now.to_i / 3600}/#{code}"
    end
  end
end
