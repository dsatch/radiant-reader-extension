module RadiantReader
  # The page an email is rendered as, from the mailer_layouts extension's
  # MessagePage (radiant-mailer_layouts-extension 0.1.1), which the old
  # reader used for every message. The email's content goes in as page
  # parts (body is the message), the page takes the message's Radiant
  # layout, and Radiant renders it, so the message's Radius tags, such as
  # <r:recipient:name />, are filled in. mailer_vars holds the email's
  # variables (:@reader, :@site, :@sender and so on), which the reader's
  # email tags read. It's never saved.
  class MessagePage < ::Page
    display_name "Email message"
    attr_accessor :mailer_vars

    def find_by_url(*) = self
    def find_by_path(*) = self

    # No group has an unsaved page as its home page.
    def homegroup = nil

    def build_parts_from_hash!(content)
      content.each do |name, value|
        (part(name) || parts.build(name: name.to_s, filter_id: "")).content = value
      end
    end
  end
end
