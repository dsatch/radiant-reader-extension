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
      headers = Messages.email(to: reader.email, subject: message.subject, config:,
                               sender_name:, sender_address:)
      site = { name: config["site.name"], url: config["site.host"] }

      page = MessagePage.new
      page.layout = message.layout || ::Layout.find_by(name: headers[:layout])
      page.title = message.subject
      page.build_parts_from_hash!(body: message.filtered_body)
      page.mailer_vars = {
        :@host => headers[:host], :@title => message.subject, :@message => message.filtered_body,
        :@group => message.group, :@sender => sender_name, :@reply_to => sender_address,
        :@reader => reader, :@site => site, :@message_layout => page.layout
      }

      mail(to: headers[:to], from: headers[:from], reply_to: headers[:reply_to], subject: headers[:subject],
           content_type: headers[:content_type], body: page.render)
    end
  end
end
