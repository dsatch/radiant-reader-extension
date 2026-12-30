require "ipaddr"

module RadiantReader
  # Who to count together when limiting what one internet address can do. A
  # home or office has a whole /64 of the newer, longer addresses.
  module InternetAddress
    module_function

    def network(address)
      ip = IPAddr.new(address.to_s)
      (ip.ipv6? && !ip.ipv4_mapped? ? ip.mask(64) : ip).to_s
    end
  end
end
