require "strscan"

module RadiantReader
  # Whether something is written as an email address, by the grammar of
  # RFC 822, section 6.1 (https://www.rfc-editor.org/rfc/rfc822#section-6.1):
  #
  #   addr-spec  = local-part "@" domain
  #   local-part = word *("." word)
  #   domain     = sub-domain *("." sub-domain)
  #
  # where a word is an atom or a quoted string, and a sub-domain an atom or
  # a [literal]. So "jo@localhost" is one, as it always was here. Comments
  # and folded lines aren't accepted. Beyond the RFC, letters outside ASCII
  # are, as in jö@example.nz.
  module EmailAddress
    SPECIALS = '()<>@,;:\\".[]'
    ATOM     = /[^\x00-\x20\x7F#{Regexp.escape(SPECIALS)}]+/n
    ESCAPED  = /\\[\x00-\x7F]/n
    QUOTED   = /"(?:#{ESCAPED}|[^"\\\r])*"/n
    LITERAL  = /\[(?:#{ESCAPED}|[^\[\]\\\r])*\]/n

    module_function

    # Read byte by byte, so any string can be asked about.
    def valid?(address)
      text = StringScanner.new(address.to_s.b)
      dotted?(text, ATOM, QUOTED) && !text.skip(/@/n).nil? && dotted?(text, ATOM, LITERAL) && text.eos?
    end

    # Moves past one or more parts with a dot between each. False if a part
    # is missing.
    def dotted?(text, *kinds)
      loop do
        return false unless kinds.any? { text.skip(_1) }
        return true unless text.skip(/\./n)
      end
    end
    private_class_method :dotted?
  end
end
