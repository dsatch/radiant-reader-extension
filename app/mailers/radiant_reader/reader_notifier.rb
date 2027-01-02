module RadiantReader
  # Sends a message to a reader, from the old app/models/reader_notifier.rb
  # with the mailer_layouts extension's layout handling. The email is the
  # message's body, filtered by its text filter, rendered as a
  # MessagePage in the message's layout, or else the layout named by the
  # email.layout setting ("email" if blank), or no layout if there's no
  # such layout. The headers follow Messages.email.
  #
  # The old method was called message, a name ActionMailer now uses itself.
  class ReaderNotifier < ActionMailer::Base
    def reader_message(reader, message, sender = nil)
      config = Radiant::Config
      sender_name = config["email.name"] || message.created_by.name
      sender_address = config["email.address"] || message.created_by.email
      send_page(reader, message.subject, message.filtered_body, sender_name:, sender_address:,
                layout: message.layout, group: message.sent_for)
    end

    # The code to sign in with (Dean, 30 Dec 2026). Its words are the
    # locale's, not a message's, since one edited to lose the code would
    # leave people unable to sign in.
    def sign_in_code(reader, code)
      config = Radiant::Config
      # A sender that's only an email address isn't a name for the subject.
      site_name = [config["site.name"], config["email.name"]].find { _1.present? && !_1.include?("@") }
      words = lambda do |key, **values|
        I18n.t("reader_extension.sign_in_code_email.#{key}", **values.transform_values { ERB::Util.html_escape(_1) })
      end
      body = [words.(:hello, name: reader.preferred_informal_name), words.(:code, code: "#{code[0, 3]} #{code[3, 3]}"),
              words.(:use, minutes: EmailRequest::MINUTES), words.(:ignore)].map { "<p>#{_1}</p>" }.join("\n")
      subject = site_name ? I18n.t("reader_extension.sign_in_code_email.subject", site: site_name) : I18n.t("reader_extension.sign_in_code_email.plain_subject")
      send_page(reader, subject, body, sender_name: site_name || config["email.address"], sender_address: config["email.address"])
    end

    private

    def send_page(reader, subject, body, sender_name:, sender_address:, layout: nil, group: nil)
      config = Radiant::Config
      headers = Messages.email(to: reader.email, subject:, config:, sender_name:, sender_address:)
      site = { name: config["site.name"], url: config["site.host"] }

      page = MessagePage.new
      page.layout = layout || ::Layout.find_by(name: headers[:layout])
      page.title = subject
      page.build_parts_from_hash!(body:)
      page.mailer_vars = {
        :@host => headers[:host], :@title => subject, :@message => body,
        :@group => group, :@sender => sender_name, :@reply_to => sender_address,
        :@reader => reader, :@site => site, :@message_layout => page.layout
      }

      mail(to: headers[:to], from: headers[:from], reply_to: headers[:reply_to], subject: headers[:subject],
           content_type: headers[:content_type], body: page.render)
    end
  end
end
